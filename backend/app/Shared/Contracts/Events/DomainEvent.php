<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Events;

use DateTimeImmutable;
use DateTimeZone;
use Illuminate\Support\Str;

/**
 * Base class for domain events (spec §25: UserRegistered, FishingSessionStarted, CatchCreated, ...).
 *
 * Every event carries a unique id so that handlers can be made idempotent
 * (see App\Shared\Infrastructure\Events\ProcessedEvents) and a UTC timestamp.
 * Events are immutable and must contain only serialisable scalar data and ids, never models.
 */
abstract readonly class DomainEvent
{
    public string $eventId;

    public DateTimeImmutable $occurredAt;

    public function __construct()
    {
        $this->eventId = (string) Str::uuid();
        $this->occurredAt = new DateTimeImmutable('now', new DateTimeZone('UTC'));
    }
}
