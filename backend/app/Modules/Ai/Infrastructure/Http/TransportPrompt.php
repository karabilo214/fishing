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
        if (! $input instanceof stdClass || ! in_array(($input->schema_version ?? null), [InputDisclosure::VERSION, InputDisclosure::RANKING_VERSION, InputDisclosure::VISION_VERSION, InputDisclosure::FISH_VISION_VERSION], true)
            || ($input->task_type ?? null) !== $call->configuration->task->value || ! $schema instanceof stdClass) {
            throw new AiCallFailure(allowFallback: false);
        }
        if (in_array($input->schema_version, [InputDisclosure::VISION_VERSION,InputDisclosure::FISH_VISION_VERSION], true)) {
            try {
                $expected = \App\Modules\Ai\Application\Generation\VisionContracts::disclosure($call->configuration);
            } catch (\App\Shared\Contracts\Ai\AiUnavailable) {
                throw new AiCallFailure(allowFallback: false);
            }
            if ($expected !== $input->schema_version
                || ! is_array($input->photos ?? null) || count($input->photos) !== 1 || count($call->images) !== 1) {
                throw new AiCallFailure(allowFallback: false);
            }
            $allowed = ['schema_version','task_type','language','photos'];
            if ($input->schema_version === InputDisclosure::FISH_VISION_VERSION) {
                $allowed[] = 'reference';
                if (!property_exists($input, 'reference')) {
                    throw new AiCallFailure(allowFallback: false);
                }
                $reference = $input->reference;
                if ($reference !== null) {
                    if (!$reference instanceof stdClass) {
                        throw new AiCallFailure(allowFallback: false);
                    }
                    $referenceKeys = array_keys(get_object_vars($reference));
                    sort($referenceKeys);
                    if ($referenceKeys !== ['description','length_m'] || !is_string($reference->description) || trim($reference->description) === '' || mb_strlen($reference->description) > 255 || (!is_int($reference->length_m) && !is_float($reference->length_m)) || !is_finite((float) $reference->length_m) || $reference->length_m <= 0) {
                        throw new AiCallFailure(allowFallback: false);
                    }
                }
            }
            $inputKeys = array_keys(get_object_vars($input));
            sort($inputKeys);
            sort($allowed);
            if ($inputKeys !== $allowed || !in_array($input->language ?? null, ['en','de','ru','uk'], true)) {
                throw new AiCallFailure(allowFallback: false);
            }
            $photos = $input->photos;
            if (!is_array($photos)) {
                throw new AiCallFailure(allowFallback: false);
            }
            $descriptor = $photos[0];
            if (! $descriptor instanceof stdClass || ($descriptor->id ?? null) !== 'photo_1' || ($descriptor->media_type ?? null) !== $call->images[0]->projection->mime) {
                throw new AiCallFailure(allowFallback: false);
            }
            $keys = array_keys(get_object_vars($descriptor));
            sort($keys);
            if ($keys !== ['id', 'media_type']) {
                throw new AiCallFailure(allowFallback: false);
            }
        }
        if ($call->images !== []) {
            if (!in_array($input->schema_version, [InputDisclosure::VISION_VERSION,InputDisclosure::FISH_VISION_VERSION], true) || ! $call->configuration->acceptsImages) {
                throw new AiCallFailure(allowFallback: false);
            }
            foreach ($call->images as $image) {
                if ($image->id !== 'photo_1') {
                    throw new AiCallFailure(allowFallback: false);
                }
                $photo = $image->projection;
                $info = @getimagesizefromstring($photo->bytes);
                if ($photo->bytes === '' || strlen($photo->bytes) > 8388608 || ! hash_equals($photo->sha256, hash('sha256', $photo->bytes)) || ! in_array($photo->mime, ['image/jpeg', 'image/webp'], true) || $info === false || $info['mime'] !== $photo->mime || $info[0] !== $photo->width || $info[1] !== $photo->height || min($photo->width, $photo->height) < 1 || max($photo->width, $photo->height) > 1024) {
                    throw new AiCallFailure(allowFallback: false);
                }
            }
        } elseif (in_array($input->schema_version, [InputDisclosure::VISION_VERSION,InputDisclosure::FISH_VISION_VERSION], true)) {
            throw new AiCallFailure(allowFallback: false);
        }
        return $call->configuration->instruction . "\n\nReturn exactly one JSON object conforming to the following JSON Schema. Do not use Markdown fences.\n" . $call->outputSchema;
    }
}
