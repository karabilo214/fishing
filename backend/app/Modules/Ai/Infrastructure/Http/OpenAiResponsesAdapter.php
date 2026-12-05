<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Http;

use App\Shared\Contracts\Ai\AiCallFailure;
use App\Shared\Contracts\Ai\AiModelCall;
use App\Shared\Contracts\Ai\AiModelReply;
use App\Shared\Contracts\Ai\AiModelReplyStatus;
use SensitiveParameter;
use stdClass;

final readonly class OpenAiResponsesAdapter implements \App\Shared\Contracts\Ai\AiVisionAdapter, \App\Shared\Contracts\Ai\AiTaskAdapterRevision
{
    public function __construct(private ProviderSettings $settings, private AiHttpTransport $http) {}
    public function provider(): string
    {
        return 'openai';
    }
    public function revision(): string
    {
        return 'openai-responses/v2';
    }
    public function revisionFor(\App\Shared\Contracts\Ai\AiTaskConfiguration $configuration): string
    {
        if ($configuration->inputContractVersion === \App\Shared\Contracts\FishingHistory\ActiveFishingAdvice::INPUT) {
            return 'openai-responses/v4-no-bite';
        }
        if ($configuration->inputContractVersion === \App\Shared\Contracts\FishingHistory\PersonalHistory::INPUT_VERSION) {
            return 'openai-responses/v3-history';
        }
        return match (\App\Modules\Ai\Application\Generation\VisionContracts::disclosure($configuration)) {
            \App\Modules\Ai\Application\Privacy\InputDisclosure::PLACE_PHOTO_VERSION => 'openai-responses/v3-place-photo',
            \App\Modules\Ai\Application\Privacy\InputDisclosure::CASTING_PHOTO_VERSION => 'openai-responses/v5-casting-photo',
            \App\Modules\Ai\Application\Privacy\InputDisclosure::COVERAGE_PHOTO_VERSION => 'openai-responses/v6-casting-coverage',
            \App\Modules\Ai\Application\Privacy\InputDisclosure::CONTEXT_PHOTO_VERSION => 'openai-responses/v9-frame-water-points',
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
        $imageContent = [['type' => 'input_text', 'text' => $call->inputJson]];
        foreach ($call->images as $image) {
            $imageContent[] = ['type' => 'input_image', 'image_url' => 'data:' . $image->projection->mime . ';base64,' . base64_encode($image->projection->bytes)];
        }
        $content = $call->images === [] ? $call->inputJson : $imageContent;
        $envelope = $this->http->post('https://api.openai.com/v1/responses', ['Authorization' => 'Bearer ' . $key, 'X-Client-Request-Id' => $call->idempotencyKey], [
            'model' => $call->configuration->remoteModel,
            'input' => [['role' => 'developer', 'content' => $instruction], ['role' => 'user', 'content' => $content]],
            'text' => ['format' => ['type' => 'json_object']], 'max_output_tokens' => $call->configuration->maxOutputTokens,
            'store' => false, 'stream' => false, 'background' => false, 'tools' => [],
        ], $call->timeoutSeconds, 'x-request-id', $call->images !== []);
        $body = $envelope->body;
        $usage = ProviderUsage::openAi($body->usage ?? null);
        if ($this->refused($body)) {
            return new AiModelReply('', AiModelReplyStatus::Refused, $usage, $envelope->requestId);
        }
        if ($envelope->status < 200 || $envelope->status >= 300 || $body === null) {
            throw new AiCallFailure($usage, $envelope->requestId, $envelope->transient() || ($envelope->status >= 200 && $envelope->status < 300), ambiguous: $call->images !== [] && ($envelope->status === 408 || $envelope->status >= 500 || ($envelope->status >= 200 && $envelope->status < 300)));
        }
        $reason = $body->incomplete_details ?? null;
        if (! is_array($body->output ?? null) || ! array_is_list($body->output)) {
            throw new AiCallFailure($usage, $envelope->requestId, ambiguous: $call->images !== []);
        }
        $texts = [];
        foreach ($body->output as $item) {
            if (! $item instanceof stdClass || ! is_string($item->type ?? null)) {
                throw new AiCallFailure($usage, $envelope->requestId, ambiguous: $call->images !== []);
            }
            if ($item->type === 'reasoning') {
                continue;
            }
            if ($item->type !== 'message' || ($item->role ?? null) !== 'assistant' || ! is_array($item->content ?? null)) {
                throw new AiCallFailure($usage, $envelope->requestId, ambiguous: $call->images !== []);
            }
            foreach ($item->content as $part) {
                if (! $part instanceof stdClass) {
                    throw new AiCallFailure($usage, $envelope->requestId, ambiguous: $call->images !== []);
                }
                if (($part->type ?? null) === 'output_text' && is_string($part->text ?? null)) {
                    $texts[] = $part->text;
                } else {
                    throw new AiCallFailure($usage, $envelope->requestId, ambiguous: $call->images !== []);
                }
            }
        }
        if (($body->status ?? null) === 'incomplete' && $reason instanceof stdClass && ($reason->reason ?? null) === 'max_output_tokens') {
            return new AiModelReply(implode('', $texts), AiModelReplyStatus::Truncated, $usage, $envelope->requestId);
        }
        if (($body->object ?? null) !== 'response' || ($body->status ?? null) !== 'completed' || ($body->error ?? null) !== null || $texts === []) {
            throw new AiCallFailure($usage, $envelope->requestId, ambiguous: $call->images !== []);
        }
        return new AiModelReply(implode('', $texts), AiModelReplyStatus::Complete, $usage, $envelope->requestId);
    }

    private function refused(?stdClass $body): bool
    {
        $details = $body->incomplete_details ?? null;
        if ($details instanceof stdClass && ($details->reason ?? null) === 'content_filter') {
            return true;
        }
        $output = $body->output ?? null;
        if (! is_array($output)) {
            return false;
        }
        foreach ($output as $item) {
            $content = $item instanceof stdClass ? ($item->content ?? null) : null;
            if (! is_array($content)) {
                continue;
            }
            foreach ($content as $part) {
                if ($part instanceof stdClass && ($part->type ?? null) === 'refusal') {
                    return true;
                }
            }
        }
        return false;
    }

}
