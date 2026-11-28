<?php

declare(strict_types=1);

namespace App\Modules\Auth\Application;

use App\Modules\Auth\Application\Data\DeviceInfo;
use App\Modules\Auth\Application\Data\IssuedSession;
use App\Modules\Auth\Domain\AuthErrorCode;
use App\Modules\Auth\Domain\Models\AccessToken;
use App\Modules\Auth\Domain\Models\Device;
use App\Modules\Auth\Domain\Models\RefreshToken;
use App\Modules\Auth\Domain\Models\User;
use Carbon\CarbonImmutable;
use Illuminate\Contracts\Config\Repository as Config;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;

/**
 * Device sessions (ADR-0004).
 *
 *  - Access token: Sanctum token, short TTL, sent as "Authorization: Bearer".
 *  - Refresh token: single use. Every refresh rotates it and extends the session, so a session
 *    expires only after the configured period of inactivity.
 *  - Reuse of an already rotated refresh token means it leaked: the whole device session is revoked
 *    (except for a short grace window that tolerates parallel requests from the same app).
 */
final readonly class SessionManager
{
    public function __construct(
        private ConnectionInterface $db,
        private Config $config,
    ) {}

    public function start(User $user, DeviceInfo $info): IssuedSession
    {
        return $this->db->transaction(function () use ($user, $info): IssuedSession {
            $device = $user->devices()->create([
                'name' => $info->name,
                'platform' => $info->platform,
                'app_version' => $info->appVersion,
                'last_used_at' => CarbonImmutable::now(),
            ]);

            return $this->issue($user, $device);
        });
    }

    public function refresh(string $plainRefreshToken): IssuedSession
    {
        // Returns the session, or the device whose leaked token was reused (revoked below, outside
        // the transaction, so that the rejection does not roll the revocation back).
        $outcome = $this->db->transaction(function () use ($plainRefreshToken): IssuedSession|Device|null {
            $token = RefreshToken::query()
                ->where('token_hash', hash('sha256', $plainRefreshToken))
                ->lockForUpdate()
                ->first();

            if ($token === null || $token->expires_at->isPast()) {
                return null;
            }

            $device = $token->device;

            if ($device->isRevoked() || $device->user->isBlocked()) {
                return null;
            }

            if ($token->used_at !== null) {
                $withinGrace = $token->used_at->diffInSeconds(CarbonImmutable::now())
                    <= $this->intConfig('auth.mobile.refresh_reuse_grace_seconds', 10);

                return $withinGrace ? null : $device;
            }

            $token->used_at = CarbonImmutable::now();
            $token->save();

            $device->last_used_at = CarbonImmutable::now();
            $device->save();

            return $this->issue($device->user, $device);
        });

        if ($outcome instanceof IssuedSession) {
            return $outcome;
        }

        if ($outcome instanceof Device) {
            Log::warning('Refresh token reuse detected, device session revoked', ['device_id' => $outcome->id]);
            $this->revoke($outcome);
        }

        throw AuthErrorCode::InvalidRefreshToken->exception();
    }

    public function revoke(Device $device): void
    {
        $this->db->transaction(function () use ($device): void {
            $device->revoked_at = CarbonImmutable::now();
            $device->save();
            $device->accessTokens()->delete();
            $device->refreshTokens()->delete();
        });
    }

    public function revokeAll(User $user): void
    {
        $user->devices()->whereNull('revoked_at')->get()->each(fn(Device $device) => $this->revoke($device));
    }

    private function issue(User $user, Device $device): IssuedSession
    {
        $now = CarbonImmutable::now();
        $accessExpiresAt = $now->addMinutes($this->intConfig('auth.mobile.access_ttl_minutes', 30));
        $refreshExpiresAt = $now->addDays($this->intConfig('auth.mobile.refresh_ttl_days', 60));

        $plainAccess = Str::random(48);
        /** @var AccessToken $accessToken */
        $accessToken = $user->tokens()->create([
            'name' => 'mobile',
            'token' => hash('sha256', $plainAccess),
            'abilities' => ['*'],
            'expires_at' => $accessExpiresAt,
            'device_id' => $device->id,
        ]);

        $plainRefresh = Str::random(64);
        $device->refreshTokens()->create([
            'token_hash' => hash('sha256', $plainRefresh),
            'expires_at' => $refreshExpiresAt,
        ]);

        // Expired access tokens of this device are useless; keep the table small.
        $device->accessTokens()->where('expires_at', '<', $now)->delete();

        return new IssuedSession(
            user: $user,
            device: $device,
            accessToken: $accessToken->id . '|' . $plainAccess,
            accessTokenExpiresAt: $accessExpiresAt,
            refreshToken: $plainRefresh,
            refreshTokenExpiresAt: $refreshExpiresAt,
        );
    }

    private function intConfig(string $key, int $default): int
    {
        $value = $this->config->get($key);

        return is_int($value) ? $value : $default;
    }
}
