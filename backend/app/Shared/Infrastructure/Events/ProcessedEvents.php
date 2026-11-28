<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Events;

use App\Shared\Contracts\Events\DomainEvent;
use Closure;
use Illuminate\Database\ConnectionInterface;

/**
 * Guarantees that a handler processes a given event at most once (spec §25).
 *
 * The "processed" mark and the handler's database changes are committed in one transaction:
 * if the handler fails, the mark is rolled back and the event can be retried.
 * Side effects outside the database (HTTP calls, push notifications) must themselves be idempotent.
 */
final readonly class ProcessedEvents
{
    public function __construct(private ConnectionInterface $db) {}

    /**
     * @param  Closure(): void  $handler
     * @return bool true if the handler ran, false if the event had already been processed
     */
    public function once(DomainEvent $event, string $handlerName, Closure $handler): bool
    {
        return $this->db->transaction(function () use ($event, $handlerName, $handler): bool {
            $inserted = $this->db->table('processed_events')->insertOrIgnore([
                'event_id' => $event->eventId,
                'handler' => $handlerName,
                'processed_at' => now('UTC'),
            ]);

            if ($inserted === 0) {
                return false;
            }

            $handler();

            return true;
        });
    }
}
