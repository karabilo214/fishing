<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Http;

use App\Shared\Contracts\Ai\AiCallFailure;
use App\Shared\Contracts\Ai\AiModelAdapter;
use App\Shared\Contracts\Ai\AiModelCall;
use App\Shared\Contracts\Ai\AiModelReply;
use App\Shared\Contracts\Ai\AiModelReplyStatus;
use SensitiveParameter;
use stdClass;

final readonly class AnthropicMessagesAdapter implements AiModelAdapter
{
    public const string API_VERSION = '2026-10-21';
    public function __construct(private ProviderSettings $settings, private AiHttpTransport $http) {}
    public function provider(): string
    {
        return 'anthropic';
    }
    public function revision(): string
    {
        return 'anthropic-messages/2026-10-21/v1';
    }
    public function available(): bool
    {
        return $this->settings->key($this->provider()) !== null;
    }
    public function generate(#[SensitiveParameter] AiModelCall $call): AiModelReply
    {
        $key = $this->settings->key($this->provider());
        if ($key === null) {
            throw new AiCallFailure(allowFallback: false);
        }
        $instruction = TransportPrompt::instruction($call, $this->provider());
        $envelope = $this->http->post('https://api.anthropic.com/v1/messages', ['x-api-key' => $key, 'anthropic-version' => self::API_VERSION], [
            'model' => $call->configuration->remoteModel, 'system' => $instruction,
            'messages' => [['role' => 'user', 'content' => $call->inputJson]],
            'max_tokens' => $call->configuration->maxOutputTokens, 'stream' => false, 'tools' => [],
        ], $call->timeoutSeconds, 'request-id');
        $body = $envelope->body;
        $usage = ProviderUsage::anthropic($body->usage ?? null);
        $reason = $body->stop_reason ?? null;
        $details = $body->stop_details ?? null;
        if ($reason === 'refusal' || ($details instanceof stdClass && ($details->type ?? null) === 'refusal')) {
            return new AiModelReply('', AiModelReplyStatus::Refused, $usage, $envelope->requestId);
        }
        if ($envelope->status < 200 || $envelope->status >= 300 || $body === null) {
            throw new AiCallFailure($usage, $envelope->requestId, $envelope->transient() || ($envelope->status >= 200 && $envelope->status < 300));
        }
        if (($body->type ?? null) !== 'message' || ($body->role ?? null) !== 'assistant' || ! is_array($body->content ?? null)
            || ! array_is_list($body->content)) {
            throw new AiCallFailure($usage, $envelope->requestId);
        }
        $texts = [];
        foreach ($body->content as $part) {
            if (! $part instanceof stdClass) {
                throw new AiCallFailure($usage, $envelope->requestId);
            }
            if (in_array($part->type ?? null, ['thinking', 'redacted_thinking'], true)) {
                continue;
            }
            if (($part->type ?? null) !== 'text' || ! is_string($part->text ?? null)) {
                throw new AiCallFailure($usage, $envelope->requestId);
            }
            $texts[] = $part->text;
        }
        if (in_array($reason, ['max_tokens', 'model_context_window_exceeded'], true)) {
            return new AiModelReply(implode('', $texts), AiModelReplyStatus::Truncated, $usage, $envelope->requestId);
        }
        if ($reason !== 'end_turn' || $texts === []) {
            throw new AiCallFailure($usage, $envelope->requestId);
        }
        return new AiModelReply(implode('', $texts), AiModelReplyStatus::Complete, $usage, $envelope->requestId);
    }
}
