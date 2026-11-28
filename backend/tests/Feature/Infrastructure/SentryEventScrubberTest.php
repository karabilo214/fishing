<?php

declare(strict_types=1);

use App\Shared\Infrastructure\Observability\SentryEventScrubber;
use Illuminate\Log\Context\Repository as ContextRepository;
use Sentry\Event;
use Sentry\UserDataBag;

it('keeps only the method, the bare url and safe headers', function (): void {
    $clean = SentryEventScrubber::scrubRequest([
        'method' => 'POST',
        'url' => 'https://api.test/api/v1/spots?lat=48.1&lon=11.5#x',
        'query_string' => 'lat=48.1&lon=11.5',
        'data' => ['password' => 'secret', 'code' => '123456'],
        'cookies' => ['session' => 'abc'],
        'env' => ['REMOTE_ADDR' => '203.0.113.7'],
        'headers' => [
            'Authorization' => ['Bearer token'],
            'Cookie' => ['session=abc'],
            'X-Forwarded-For' => ['203.0.113.7'],
            'User-Agent' => ['FishTactix/1.0'],
            'X-Request-Id' => ['req-12345678'],
        ],
    ]);

    expect($clean)->toBe([
        'method' => 'POST',
        'url' => 'https://api.test/api/v1/spots',
        'headers' => [
            'User-Agent' => ['FishTactix/1.0'],
            'X-Request-Id' => ['req-12345678'],
        ],
    ]);
});

it('removes user data and tags the request id', function (): void {
    app(ContextRepository::class)->add('request_id', 'req-abcdef12');

    $event = Event::createEvent();
    $event->setUser(new UserDataBag(id: 'user-1', email: 'a@example.com', ipAddress: '203.0.113.7'));
    $event->setRequest(['url' => 'https://api.test/up?x=1', 'method' => 'GET']);

    $result = SentryEventScrubber::beforeSend($event);

    expect($result->getUser())->toBeNull()
        ->and($result->getTags())->toMatchArray(['request_id' => 'req-abcdef12'])
        ->and($result->getRequest())->toBe(['method' => 'GET', 'url' => 'https://api.test/up']);
});
