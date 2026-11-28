<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Events;

use App\Shared\Contracts\Events\DomainEvent;
use Closure;
use Illuminate\Support\Facades\App;

/**
 * Job middleware for queued listeners: skips an event the listener has already processed.
 *
 *     public function middleware(SomethingHappened $event): array
 *     {
 *         return [new HandleEventOnce($event, self::class)];
 *     }
 */
final readonly class HandleEventOnce
{
    public function __construct(
        private DomainEvent $event,
        private string $handlerName,
    ) {}

    public function handle(object $job, Closure $next): void
    {
        App::make(ProcessedEvents::class)->once(
            $this->event,
            $this->handlerName,
            static function () use ($job, $next): void {
                $next($job);
            },
        );
    }
}
