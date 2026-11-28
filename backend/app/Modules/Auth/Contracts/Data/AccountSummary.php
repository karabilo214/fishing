<?php

declare(strict_types=1);

namespace App\Modules\Auth\Contracts\Data;

use DateTimeImmutable;

final readonly class AccountSummary
{
    public function __construct(
        public string $id,
        public string $email,
        public bool $emailVerified,
        public bool $hasPassword,
        public string $locale,
        public ?DateTimeImmutable $createdAt = null,
        public ?DateTimeImmutable $blockedAt = null,
        public ?DateTimeImmutable $deletionScheduledFor = null,
        /** @var list<string> */
        public array $identityProviders = [],
        public int $activeDevices = 0,
    ) {}
}
