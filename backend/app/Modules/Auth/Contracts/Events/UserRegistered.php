<?php

declare(strict_types=1);

namespace App\Modules\Auth\Contracts\Events;

use App\Shared\Contracts\Events\DomainEvent;
use Illuminate\Contracts\Events\ShouldDispatchAfterCommit;

/**
 * A new account was created (spec §25). Other modules create their per-user data on it
 * (profile, preferences, trial subscription) and must handle it idempotently.
 */
final readonly class UserRegistered extends DomainEvent implements ShouldDispatchAfterCommit
{
    public function __construct(
        public string $userId,
        public string $locale,
    ) {
        parent::__construct();
    }
}
