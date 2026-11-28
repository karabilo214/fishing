<?php

declare(strict_types=1);

namespace App\Modules\Auth\Application\Data;

use App\Modules\Auth\Domain\Models\Device;
use App\Modules\Auth\Domain\Models\User;
use DateTimeImmutable;

/**
 * Freshly issued token pair. Plain token values exist only here and are never stored.
 */
final readonly class IssuedSession
{
    public function __construct(
        public User $user,
        public Device $device,
        public string $accessToken,
        public DateTimeImmutable $accessTokenExpiresAt,
        public string $refreshToken,
        public DateTimeImmutable $refreshTokenExpiresAt,
        public bool $deletionCancelled = false,
    ) {}

    public function withDeletionCancelled(bool $cancelled): self
    {
        return new self(
            $this->user,
            $this->device,
            $this->accessToken,
            $this->accessTokenExpiresAt,
            $this->refreshToken,
            $this->refreshTokenExpiresAt,
            $cancelled,
        );
    }
}
