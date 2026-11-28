<?php

declare(strict_types=1);

use App\Shared\Contracts\Events\DomainEvent;
use App\Shared\Infrastructure\Events\HandleEventOnce;
use App\Shared\Infrastructure\Events\ProcessedEvents;
use Illuminate\Support\Facades\DB;

final readonly class SomethingHappened extends DomainEvent {}

it('gives every event a unique id and a UTC timestamp', function (): void {
    $a = new SomethingHappened();
    $b = new SomethingHappened();

    expect($a->eventId)->not->toBe($b->eventId)
        ->and($a->occurredAt->getTimezone()->getName())->toBe('UTC');
});

it('runs a handler only once per event', function (): void {
    $event = new SomethingHappened();
    $runs = 0;
    $processed = app(ProcessedEvents::class);

    $first = $processed->once($event, 'handler-a', function () use (&$runs): void {
        $runs++;
    });
    $second = $processed->once($event, 'handler-a', function () use (&$runs): void {
        $runs++;
    });

    expect($first)->toBeTrue()->and($second)->toBeFalse()->and($runs)->toBe(1);
});

it('lets different handlers process the same event', function (): void {
    $event = new SomethingHappened();
    $processed = app(ProcessedEvents::class);

    expect($processed->once($event, 'handler-a', fn() => null))->toBeTrue()
        ->and($processed->once($event, 'handler-b', fn() => null))->toBeTrue();
});

it('allows a retry when the handler fails', function (): void {
    $event = new SomethingHappened();
    $processed = app(ProcessedEvents::class);

    expect(fn() => $processed->once($event, 'handler-a', fn() => throw new RuntimeException('boom')))
        ->toThrow(RuntimeException::class);

    expect(DB::table('processed_events')->count())->toBe(0)
        ->and($processed->once($event, 'handler-a', fn() => null))->toBeTrue();
});

it('skips an already processed event in the queued listener middleware', function (): void {
    $event = new SomethingHappened();
    $runs = 0;
    $middleware = new HandleEventOnce($event, 'listener');
    $next = function () use (&$runs): void {
        $runs++;
    };

    $middleware->handle(new stdClass(), $next);
    $middleware->handle(new stdClass(), $next);

    expect($runs)->toBe(1);
});
