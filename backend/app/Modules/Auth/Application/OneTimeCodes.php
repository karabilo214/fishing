<?php

declare(strict_types=1);

namespace App\Modules\Auth\Application;

use App\Modules\Auth\Domain\AuthErrorCode;
use App\Modules\Auth\Domain\Enums\CodePurpose;
use App\Modules\Auth\Domain\Models\OneTimeCode;
use App\Modules\Auth\Domain\Models\User;
use Carbon\CarbonImmutable;
use Illuminate\Contracts\Config\Repository as Config;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Database\Eloquent\Builder;

/**
 * Six-digit codes sent by email (ADR-0004).
 *
 * Only an HMAC of the code is stored. A new code invalidates the previous one of the same purpose.
 * Each code accepts a limited number of attempts; brute force is further limited by route throttling.
 */
final readonly class OneTimeCodes
{
    public function __construct(
        private Config $config,
        private ConnectionInterface $db,
    ) {}

    public function issue(User $user, CodePurpose $purpose): string
    {
        $this->pending($user, $purpose)->update(['consumed_at' => CarbonImmutable::now()]);

        $code = str_pad((string) random_int(0, 999_999), 6, '0', STR_PAD_LEFT);

        OneTimeCode::query()->create([
            'user_id' => $user->id,
            'purpose' => $purpose,
            'code_hash' => $this->hash($user, $code),
            'expires_at' => CarbonImmutable::now()->addMinutes($this->intConfig('auth.mobile.code_ttl_minutes', 15)),
        ]);

        return $code;
    }

    /**
     * Consumes the code or throws auth_invalid_code / auth_code_attempts_exceeded.
     *
     * Runs in its own transaction and throws only after commit, so a failed attempt is always counted.
     * Must not be called inside another transaction.
     */
    public function consume(User $user, CodePurpose $purpose, string $code): void
    {
        $error = $this->db->transaction(function () use ($user, $purpose, $code): ?AuthErrorCode {
            $record = $this->pending($user, $purpose)->latest('created_at')->lockForUpdate()->first();

            if ($record === null || $record->expires_at->isPast()) {
                return AuthErrorCode::InvalidCode;
            }

            if ($record->attempts >= $this->intConfig('auth.mobile.code_max_attempts', 5)) {
                return AuthErrorCode::CodeAttemptsExceeded;
            }

            if (! hash_equals($record->code_hash, $this->hash($user, $code))) {
                $record->increment('attempts');

                return AuthErrorCode::InvalidCode;
            }

            $record->consumed_at = CarbonImmutable::now();
            $record->save();

            return null;
        });

        if ($error !== null) {
            throw $error->exception();
        }
    }

    /**
     * @return Builder<OneTimeCode>
     */
    private function pending(User $user, CodePurpose $purpose): Builder
    {
        return OneTimeCode::query()
            ->where('user_id', $user->id)
            ->where('purpose', $purpose)
            ->whereNull('consumed_at');
    }

    private function hash(User $user, string $code): string
    {
        $key = $this->config->get('app.key');

        return hash_hmac('sha256', $user->id . '|' . $code, is_string($key) ? $key : '');
    }

    private function intConfig(string $key, int $default): int
    {
        $value = $this->config->get($key);

        return is_int($value) ? $value : $default;
    }
}
