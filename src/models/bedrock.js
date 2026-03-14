import AnthropicBedrock from '@anthropic-ai/bedrock-sdk';
import { strictFormat } from '../utils/text.js';
import { getKey, hasKey } from '../utils/keys.js';
import { writeFileSync, readFileSync, existsSync } from 'fs';

const DEFAULT_BEDROCK_MODEL = 'us.anthropic.claude-sonnet-4-5-20250929-v1:0';
const DEFAULT_AWS_REGION = 'us-east-1';
const DEFAULT_MAX_TOKENS = 4096;
const THINKING_TOKEN_BUFFER = 1000;
const MAX_RETRIES = 5;
const BASE_RETRY_DELAY_MS = 3000;

const resolveAwsRegion = (params) =>
    params?.aws_region || process.env.AWS_REGION || DEFAULT_AWS_REGION;

const buildAwsCredentials = () => {
    const hasExplicitCredentials =
        hasKey('AWS_ACCESS_KEY_ID') && hasKey('AWS_SECRET_ACCESS_KEY');

    if (!hasExplicitCredentials) return {};

    return {
        awsAccessKey: getKey('AWS_ACCESS_KEY_ID'),
        awsSecretKey: getKey('AWS_SECRET_ACCESS_KEY'),
    };
};

const buildBedrockConfig = (awsRegion) => ({
    awsRegion,
    ...buildAwsCredentials(),
});

const resolveMaxTokens = (params) => {
    if (params.max_tokens) return params;

    const maxTokens = params.thinking?.budget_tokens
        ? params.thinking.budget_tokens + THINKING_TOKEN_BUFFER
        : DEFAULT_MAX_TOKENS;

    return { ...params, max_tokens: maxTokens };
};

const extractTextFromResponse = (response) => {
    const textContent = response.content.find(
        (contentBlock) => contentBlock.type === 'text'
    );

    if (textContent) return textContent.text;

    console.warn('No text content found in the Bedrock response.');
    return 'No response from Bedrock.';
};

const createImageMessage = (turns, systemMessage, imageBuffer) => [
    ...turns,
    {
        role: 'user',
        content: [
            { type: 'text', text: systemMessage },
            {
                type: 'image',
                source: {
                    type: 'base64',
                    media_type: 'image/jpeg',
                    data: imageBuffer.toString('base64'),
                },
            },
        ],
    },
];

const sanitizeBedrockParams = (params) => {
    const { aws_region, ...bedrockRequestParams } = params;
    return bedrockRequestParams;
};

const isRetryableError = (err) => {
    if (err.status === 429 || err.status === 503 || err.status === 529) return true;

    const retryablePatterns = [
        'too many requests',
        'throttl',
        'rate exceeded',
        'overloaded',
        'service unavailable',
        'model timeout',
        'ECONNRESET',
        'ETIMEDOUT',
        'socket hang up',
        '429',
        '503',
    ];
    const errorString = `${err.name || ''} ${err.message || ''} ${err.code || ''}`.toLowerCase();
    return retryablePatterns.some((pattern) => errorString.includes(pattern));
};

const COST_PER_MILLION_INPUT = 3.0;
const COST_PER_MILLION_OUTPUT = 15.0;
const USAGE_FILE = './bedrock-usage.json';

const loadUsage = () => {
    if (!existsSync(USAGE_FILE)) return {};
    try {
        return JSON.parse(readFileSync(USAGE_FILE, 'utf8'));
    } catch {
        return {};
    }
};

const saveUsage = (usage) => {
    try {
        writeFileSync(USAGE_FILE, JSON.stringify(usage, null, 2));
    } catch (err) {
        console.warn('Failed to save usage:', err.message);
    }
};

const trackTokenUsage = (agentName, inputTokens, outputTokens) => {
    const usage = loadUsage();
    const today = new Date().toISOString().split('T')[0];

    if (!usage[today]) usage[today] = {};
    if (!usage[today][agentName]) usage[today][agentName] = { input_tokens: 0, output_tokens: 0, requests: 0 };

    usage[today][agentName].input_tokens += inputTokens;
    usage[today][agentName].output_tokens += outputTokens;
    usage[today][agentName].requests += 1;

    saveUsage(usage);
};

const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

const retryWithBackoff = async (requestFn, agentName) => {
    for (let attempt = 0; attempt <= MAX_RETRIES; attempt++) {
        try {
            return await requestFn();
        } catch (err) {
            const isLastAttempt = attempt === MAX_RETRIES;
            const shouldRetry = isRetryableError(err) && !isLastAttempt;

            if (!shouldRetry) throw err;

            const jitter = Math.random() * 1000;
            const backoffMs = BASE_RETRY_DELAY_MS * Math.pow(2, attempt) + jitter;
            console.log(`[${agentName}] Bedrock throttled (attempt ${attempt + 1}/${MAX_RETRIES}), retrying in ${Math.round(backoffMs)}ms...`);
            await delay(backoffMs);
        }
    }
};

export class Bedrock {
    static prefix = 'bedrock';

    constructor(model_name, url, params) {
        this.model_name = model_name;
        this.params = params || {};

        const awsRegion = resolveAwsRegion(this.params);
        const bedrockConfig = buildBedrockConfig(awsRegion);

        this.bedrockClient = new AnthropicBedrock(bedrockConfig);
    }

    async sendRequest(turns, systemMessage) {
        const messages = strictFormat(turns);
        const resolvedParams = resolveMaxTokens(sanitizeBedrockParams(this.params));
        const modelId = this.model_name || DEFAULT_BEDROCK_MODEL;

        try {
            console.log(`Awaiting Bedrock response from ${modelId}...`);

            const response = await retryWithBackoff(
                () => this.bedrockClient.messages.create({
                    model: modelId,
                    system: systemMessage,
                    messages,
                    ...resolvedParams,
                }),
                modelId
            );

            const inputTokens = response.usage?.input_tokens || 0;
            const outputTokens = response.usage?.output_tokens || 0;
            trackTokenUsage(modelId, inputTokens, outputTokens);
            console.log(`Received. (in: ${inputTokens}, out: ${outputTokens})`);
            return extractTextFromResponse(response);
        } catch (err) {
            console.error(`[${modelId}] Bedrock error:`, err.name, err.message);

            if (err.message?.includes('does not support image input')) {
                return 'Vision is only supported by certain models.';
            }

            return 'My brain disconnected, try again.';
        }
    }

    async sendVisionRequest(turns, systemMessage, imageBuffer) {
        const imageMessages = createImageMessage(turns, systemMessage, imageBuffer);
        return this.sendRequest(imageMessages, systemMessage);
    }

    async embed(text) {
        throw new Error('Embeddings are not supported by Bedrock.');
    }
}
