<?php

declare(strict_types=1);

namespace App\Modules\Auth\Contracts\Data;

final readonly class AccountPage
{
    /**
     * @param  list<AccountSummary>  $accounts
     */
    public function __construct(
        public array $accounts,
        public ?string $nextCursor,
    ) {}
}
