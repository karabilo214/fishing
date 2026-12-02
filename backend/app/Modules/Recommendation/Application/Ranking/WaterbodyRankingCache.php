<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Application\Ranking;

use App\Modules\Recommendation\Domain\Cache\FactFingerprint;
use App\Shared\Contracts\Ai\AiAnswerValidation;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiResponseRejected;
use App\Shared\Contracts\Ai\AiTaskConfiguration;
use App\Shared\Contracts\Ai\CheckedAiAnswer;
use App\Shared\Contracts\Operations\OperationContext;
use Carbon\CarbonImmutable;
use DateMalformedStringException;
use DateTimeImmutable;
use Illuminate\Contracts\Cache\Repository;
use Illuminate\Contracts\Encryption\DecryptException;
use Illuminate\Contracts\Encryption\Encrypter;
use JsonException;
use stdClass;

final readonly class WaterbodyRankingCache
{
    public function __construct(private Repository $cache, private Encrypter $encrypter, private AiJsonContracts $contracts, private AiAnswerValidation $validation) {}

    public function read(AiTaskConfiguration $configuration, OperationContext $context, string $inputJson): ?CheckedAiAnswer
    {
        $input = $this->contracts->input($configuration, $inputJson);
        $key = $this->key($configuration, $context, $input);
        $encrypted = $this->cache->get($key);
        if (! is_string($encrypted)) {
            return null;
        }
        try {
            $record = json_decode($this->encrypter->decryptString($encrypted), flags: JSON_THROW_ON_ERROR);
            if (! $record instanceof stdClass || ($record->key ?? null) !== $key || ! is_string($record->expires_at ?? null)
                || ! is_string($record->answer ?? null) || new DateTimeImmutable($record->expires_at) <= CarbonImmutable::now('UTC')) {
                $this->cache->forget($key);
                return null;
            }
            $checked = $this->validation->validate($configuration, $context, $inputJson, $record->answer);
            $expiry = $this->expiry($input, $checked);
            return $expiry !== null && $expiry > CarbonImmutable::now('UTC') ? $checked : null;
        } catch (DecryptException|JsonException|DateMalformedStringException|AiResponseRejected) {
            $this->cache->forget($key);
            return null;
        }
    }

    public function store(AiTaskConfiguration $configuration, OperationContext $context, string $inputJson, string $answer): bool
    {
        $input = $this->contracts->input($configuration, $inputJson);
        $checked = $this->validation->validate($configuration, $context, $inputJson, $answer);
        $expires = $this->expiry($input, $checked);
        if ($expires === null || $expires <= CarbonImmutable::now('UTC')) {
            return false;
        }
        $key = $this->key($configuration, $context, $input);
        return $this->cache->put($key, $this->encrypter->encryptString(json_encode(['key' => $key, 'expires_at' => $expires->format(DATE_ATOM),
            'answer' => $checked->json()], JSON_THROW_ON_ERROR)), $expires);
    }

    private function key(AiTaskConfiguration $configuration, OperationContext $context, stdClass $input): string
    {
        $facts = $input->facts;
        if (! $facts instanceof stdClass) {
            throw new AiResponseRejected(\App\Shared\Contracts\Ai\AiRejectionReason::Facts);
        }
        $payload = ['configuration' => $configuration, 'owner' => strtolower($context->userId), 'candidates' => $input->candidates,
            'language' => $input->language, 'facts' => FactFingerprint::normalize($facts)];
        return 'recommendations:ranking:v1:' . hash_hmac('sha256', json_encode($this->ordered((object) $payload), JSON_THROW_ON_ERROR), $this->encrypter->getKey());
    }

    private function expiry(stdClass $input, CheckedAiAnswer $checked): ?DateTimeImmutable
    {
        $answer = json_decode($checked->json(), flags: JSON_THROW_ON_ERROR);
        $facts = $input->facts;
        if (! $answer instanceof stdClass || ! is_string($answer->valid_until ?? null) || $answer->status === 'unavailable'
            || ! $facts instanceof stdClass || ! $facts->sections instanceof stdClass || ! $facts->period instanceof stdClass
            || ! is_string($facts->period->end_exclusive)) {
            return null;
        }
        $expiry = min(new DateTimeImmutable($answer->valid_until), new DateTimeImmutable($facts->period->end_exclusive));
        foreach (get_object_vars($facts->sections) as $name => $section) {
            if (! str_ends_with($name, '_weather')) {
                continue;
            }
            if (! $section instanceof stdClass || ! is_string($section->expires_at ?? null) || ! is_array($section->sources)) {
                return null;
            }
            foreach ([$section, ...$section->sources] as $source) {
                if (! $source instanceof stdClass || ! is_string($source->expires_at ?? null)) {
                    return null;
                }
                $expiry = min($expiry, new DateTimeImmutable($source->expires_at));
            }
        }
        return $expiry;
    }

    private function ordered(mixed $value): mixed
    {
        if (is_object($value)) {
            $fields = get_object_vars($value);
            ksort($fields);
            return (object) array_map($this->ordered(...), $fields);
        }
        return is_array($value) ? array_map($this->ordered(...), $value) : $value;
    }
}
