<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Http;

use App\Modules\Ai\Application\Privacy\InputDisclosure;
use App\Shared\Contracts\Ai\AiCallFailure;
use App\Shared\Contracts\Ai\AiModelCall;
use JsonException;
use SensitiveParameter;
use stdClass;

/** Wire-format wrapper only. Changing this wrapper requires new adapter revisions. */
final class TransportPrompt
{
    public static function instruction(#[SensitiveParameter] AiModelCall $call, string $provider): string
    {
        if ($call->configuration->provider !== $provider || $call->configuration->remoteModel === ''
            || $call->configuration->maxOutputTokens < 1 || $call->configuration->maxOutputTokens > $call->configuration->modelMaxOutputTokens
            || ! is_finite($call->timeoutSeconds) || $call->timeoutSeconds < 0.001 || $call->timeoutSeconds > 45
            || ! preg_match('/^[a-f0-9]{64}$/D', $call->idempotencyKey)
            || ! hash_equals($call->configuration->instructionSha256, hash('sha256', $call->configuration->instruction))
            || strlen($call->inputJson) > 2 * 1024 * 1024 || strlen($call->outputSchema) > 2 * 1024 * 1024) {
            throw new AiCallFailure(allowFallback: false);
        }
        try {
            $input = json_decode($call->inputJson, depth: 64, flags: JSON_THROW_ON_ERROR);
            $schema = json_decode($call->outputSchema, depth: 64, flags: JSON_THROW_ON_ERROR);
        } catch (JsonException) {
            throw new AiCallFailure(allowFallback: false);
        }
        if (! $input instanceof stdClass || ($input->schema_version ?? null) !== InputDisclosure::VERSION
            || ($input->task_type ?? null) !== $call->configuration->task->value || ! $schema instanceof stdClass) {
            throw new AiCallFailure(allowFallback: false);
        }
        return $call->configuration->instruction . "\n\nReturn exactly one JSON object conforming to the following JSON Schema. Do not use Markdown fences.\n" . $call->outputSchema;
    }
}
