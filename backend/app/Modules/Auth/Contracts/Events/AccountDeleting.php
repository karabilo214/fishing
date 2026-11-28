<?php

declare(strict_types=1);

namespace App\Modules\Auth\Contracts\Events;

use App\Shared\Contracts\Events\DomainEvent;

/**
 * The account is about to be deleted for good (spec §29, AC-020). Dispatched synchronously,
 * before the database rows are removed: modules delete data that a cascade cannot reach
 * (files, external provider data). Listeners must be idempotent and must not throw.
 */
final readonly class AccountDeleting extends DomainEvent
{
    public function __construct(public string $userId)
    {
        parent::__construct();
    }
}
