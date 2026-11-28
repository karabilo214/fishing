<?php

declare(strict_types=1);

namespace App\Modules\Auth\Contracts\Data;

final readonly class AccountSummary
{
    public function __construct(
        public string $id,
        public string $email,
        public bool $emailVerified,
        public bool $hasPassword,
        public string $locale,
    ) {}
}
