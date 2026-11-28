<?php

declare(strict_types=1);

namespace App\Modules\User\Application;

use App\Modules\Auth\Contracts\Events\UserRegistered;
use App\Shared\Infrastructure\Events\ProcessedEvents;

/**
 * Creates the profile with a public id and default (metric) preferences for every new account.
 */
final readonly class CreateProfileOnRegistration
{
    public function __construct(
        private ProfileService $profiles,
        private ProcessedEvents $processed,
    ) {}

    public function handle(UserRegistered $event): void
    {
        $this->processed->once($event, self::class, function () use ($event): void {
            $this->profiles->ensure($event->userId);
        });
    }
}
