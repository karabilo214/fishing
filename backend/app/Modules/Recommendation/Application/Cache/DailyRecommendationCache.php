<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Application\Cache;

use App\Modules\Recommendation\Domain\Cache\DailyCacheIdentity;
use App\Modules\Recommendation\Domain\Cache\SelectedFishingPoint;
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

/** Reuses verified answers only. Cache misses never schedule or charge a model request. */
final readonly class DailyRecommendationCache
{
    public function __construct(private Repository $cache, private Encrypter $encrypter, private AiJsonContracts $contracts, private AiAnswerValidation $validation) {}

    public function read(AiTaskConfiguration $configuration, OperationContext $context, string $inputJson, ?SelectedFishingPoint $point = null): ?CheckedAiAnswer
    {
        $input = $this->contracts->input($configuration, $inputJson);
        $identity = new DailyCacheIdentity($configuration, $context->userId, $input, $point);
        $key = $this->key($identity);
        $encrypted = $this->cache->get($key);
        if (! is_string($encrypted)) {
            return null;
        }
        try {
            $record = json_decode($this->encrypter->decryptString($encrypted), flags: JSON_THROW_ON_ERROR);
            if (! $record instanceof stdClass || ($record->identity ?? null) !== $identity->digest
                || ! is_string($record->expires_at ?? null) || ! is_string($record->answer ?? null)
                || new DateTimeImmutable($record->expires_at) <= CarbonImmutable::now('UTC')
                || $identity->weatherExpiresAt === null || $identity->weatherExpiresAt <= CarbonImmutable::now('UTC')) {
                $this->cache->forget($key);
                return null;
            }
            $answer = json_decode($record->answer, flags: JSON_THROW_ON_ERROR);
            if (! $answer instanceof stdClass || ! is_string($answer->valid_until ?? null)) {
                $this->cache->forget($key);
                return null;
            }
            // Restrict delivery validity to both the original cache bound and current weather.
            $until = min(new DateTimeImmutable($answer->valid_until), new DateTimeImmutable($record->expires_at), $identity->weatherExpiresAt);
            $answer->valid_until = $until->format(DATE_ATOM);
            // Recheck current account/object access, rules, source values and expiry on every hit.
            return $this->validation->validate($configuration, $context, $inputJson, json_encode($answer, JSON_THROW_ON_ERROR));
        } catch (DecryptException|JsonException|DateMalformedStringException|AiResponseRejected) {
            $this->cache->forget($key);
            return null;
        }
    }

    public function store(AiTaskConfiguration $configuration, OperationContext $context, string $inputJson, string $answerJson, ?SelectedFishingPoint $point = null): bool
    {
        $input = $this->contracts->input($configuration, $inputJson);
        $identity = new DailyCacheIdentity($configuration, $context->userId, $input, $point);
        $checked = $this->validation->validate($configuration, $context, $inputJson, $answerJson);
        $answer = json_decode($checked->json(), flags: JSON_THROW_ON_ERROR);
        if (! $answer instanceof stdClass || ! is_string($answer->valid_until ?? null) || $answer->status === 'unavailable' || $identity->weatherExpiresAt === null) {
            return false;
        }
        $facts = $input->facts;
        if (! $facts instanceof stdClass || ! $facts->period instanceof stdClass || ! is_string($facts->period->end_exclusive)) {
            return false;
        }
        $expires = min(new DateTimeImmutable($answer->valid_until), $identity->weatherExpiresAt, new DateTimeImmutable($facts->period->end_exclusive));
        if ($expires <= CarbonImmutable::now('UTC')) {
            return false;
        }
        $record = json_encode(['identity' => $identity->digest, 'expires_at' => $expires->format(DATE_ATOM), 'answer' => $checked->json()], JSON_THROW_ON_ERROR);
        return $this->cache->put($this->key($identity), $this->encrypter->encryptString($record), $expires);
    }

    private function key(DailyCacheIdentity $identity): string
    {
        return 'recommendations:daily:v1:' . hash_hmac('sha256', $identity->digest, $this->encrypter->getKey());
    }
}
