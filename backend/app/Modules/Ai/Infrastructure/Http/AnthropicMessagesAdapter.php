<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Http;

use App\Shared\Contracts\Ai\AiCallFailure;
use App\Shared\Contracts\Ai\AiModelCall;
use App\Shared\Contracts\Ai\AiModelReply;
use App\Shared\Contracts\Ai\AiModelReplyStatus;
use SensitiveParameter;
use stdClass;

final readonly class AnthropicMessagesAdapter implements \App\Shared\Contracts\Ai\AiVisionAdapter, \App\Shared\Contracts\Ai\AiTaskAdapterRevision
{
    public const string API_VERSION = '2026-10-21';
    public function __construct(private ProviderSettings $settings, private AiHttpTransport $http) {}
    public function provider(): string
    {
        return 'anthropic';
    }
    public function revision(): string
    {
        return 'anthropic-messages/2026-10-21/v2';
    }
    public function revisionFor(\App\Shared\Contracts\Ai\AiTaskConfiguration $configuration): string
    {
        if ($configuration->inputContractVersion === \App\Shared\Contracts\FishingHistory\ActiveFishingAdvice::INPUT) {
            return 'anthropic-messages/v4-no-bite';
        }
        if ($configuration->inputContractVersion === \App\Shared\Contracts\FishingHistory\PersonalHistory::INPUT_VERSION) {
            return 'anthropic-messages/v3-history';
        }
        return match (\App\Modules\Ai\Application\Generation\VisionContracts::disclosure($configuration)) {
            \App\Modules\Ai\Application\Privacy\InputDisclosure::PLACE_PHOTO_VERSION => 'anthropic-messages/v3-place-photo',
            \App\Modules\Ai\Application\Privacy\InputDisclosure::CASTING_PHOTO_VERSION => 'anthropic-messages/v5-casting-photo',
            \App\Modules\Ai\Application\Privacy\InputDisclosure::COVERAGE_PHOTO_VERSION => 'anthropic-messages/v6-casting-coverage',
            \App\Modules\Ai\Application\Privacy\InputDisclosure::CONTEXT_PHOTO_VERSION => 'anthropic-messages/v9-frame-water-points',
            default => $this->revision(),
        };
    }
    public function available(): bool
    {
        return $this->settings->key($this->provider()) !== null;
    }
    public function generate(#[SensitiveParameter] AiModelCall $call): AiModelReply
    {
        $key = $this->settings->key($this->provider());
        if ($key === null) {
            throw new AiCallFailure(allowFallback: false, dispatched: false);
        }
        $instruction = TransportPrompt::instruction($call, $this->provider());
        $imageContent = [['type' => 'text', 'text' => $call->inputJson]];
        foreach ($call->images as $image) {
            $imageContent[] = ['type' => 'image', 'source' => ['type' => 'base64', 'media_type' => $image->projection->mime, 'data' => base64_encode($image->projection->bytes)]];
        }
        $content = $call->images === [] ? $call->inputJson : $imageContent;
        $envelope = $this->http->post('https://api.anthropic.com/v1/messages', ['x-api-key' => $key, 'anthropic-version' => self::API_VERSION], [
            'model' => $call->configuration->remoteModel, 'system' => $instruction,
            'messages' => [['role' => 'user', 'content' => $content]],
            'max_tokens' => $call->configuration->maxOutputTokens, 'stream' => false, 'tools' => [],
        ], $call->timeoutSeconds, 'request-id', $call->images !== []);
        $body = $envelope->body;
        $usage = ProviderUsage::anthropic($body->usage ?? null);
        $reason = $body->stop_reason ?? null;
        $details = $body->stop_details ?? null;
        if ($reason === 'refusal' || ($details instanceof stdClass && ($details->type ?? null) === 'refusal')) {
            return new AiModelReply('', AiModelReplyStatus::Refused, $usage, $envelope->requestId);
        }
        if ($envelope->status < 200 || $envelope->status >= 300 || $body === null) {
            throw new AiCallFailure($usage, $envelope->requestId, $envelope->transient() || ($envelope->status >= 200 && $envelope->status < 300), ambiguous: $call->images !== [] && ($envelope->status === 408 || $envelope->status >= 500 || ($envelope->status >= 200 && $envelope->status < 300)));
        }
        if (($body->type ?? null) !== 'message' || ($body->role ?? null) !== 'assistant' || ! is_array($body->content ?? null)
            || ! array_is_list($body->content)) {
            throw new AiCallFailure($usage, $envelope->requestId, ambiguous: $call->images !== []);
        }
        $texts = [];
        foreach ($body->content as $part) {
            if (! $part instanceof stdClass) {
                throw new AiCallFailure($usage, $envelope->requestId, ambiguous: $call->images !== []);
            }
            if (in_array($part->type ?? null, ['thinking', 'redacted_thinking'], true)) {
                continue;
            }
            if (($part->type ?? null) !== 'text' || ! is_string($part->text ?? null)) {
                throw new AiCallFailure($usage, $envelope->requestId, ambiguous: $call->images !== []);
            }
            $texts[] = $part->text;
        }
        if (in_array($reason, ['max_tokens', 'model_context_window_exceeded'], true)) {
            return new AiModelReply(implode('', $texts), AiModelReplyStatus::Truncated, $usage, $envelope->requestId);
        }
        if ($reason !== 'end_turn' || $texts === []) {
            throw new AiCallFailure($usage, $envelope->requestId, ambiguous: $call->images !== []);
        }
        return new AiModelReply(implode('', $texts), AiModelReplyStatus::Complete, $usage, $envelope->requestId);
    }
}
