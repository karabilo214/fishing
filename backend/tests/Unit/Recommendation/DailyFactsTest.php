<?php

declare(strict_types=1);

use App\Modules\Recommendation\Application\DailyFactCollector;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Recommendation\DailyFactSource;
use App\Shared\Contracts\Recommendation\DailyFactsRequest;
use App\Shared\Contracts\Recommendation\FactSection;
use App\Shared\Contracts\Recommendation\RecommendationWaterbodies;
use App\Shared\Contracts\Recommendation\RecommendationWaterbody;
use App\Shared\Exceptions\ApiException;

function dailyRequest(string $date = '2026-10-25', string $zone = 'Europe/Berlin'): DailyFactsRequest
{
    return new DailyFactsRequest('11111111-1111-4111-8111-111111111111', $date, $zone, new DateTimeImmutable('2026-10-25T12:00:00Z'));
}

it('uses calendar days across both daylight-saving transitions', function (): void {
    expect(dailyRequest()->end->getTimestamp() - dailyRequest()->start->getTimestamp())->toBe(25 * 3600);
    $spring = dailyRequest('2026-03-29');
    expect($spring->end->getTimestamp() - $spring->start->getTimestamp())->toBe(23 * 3600);
});

it('rejects invalid or overflowing dates instead of silently normalising', function (string $date): void {
    dailyRequest($date);
})->with(['2026-02-30', '2026-2-03', '', '2026-10-25T00:00:00Z'])->throws(InvalidArgumentException::class);

it('distinguishes a known zero from missing and expired data', function (): void {
    $now = new DateTimeImmutable('2026-10-25T12:00:00Z');
    $known = FactSection::known(['wind_speed_m_s' => 0.0], [['id' => 'source']], $now);
    expect($known->toArray($now))->toMatchArray(['status' => 'available', 'stale' => true, 'data' => ['wind_speed_m_s' => 0.0]])
        ->and(FactSection::missing('unavailable')->toArray($now))->toMatchArray(['status' => 'missing', 'data' => null, 'stale' => false]);
});

it('fails for an unknown waterbody before collecting any personal or external facts', function (): void {
    $waterbodies = new class implements RecommendationWaterbodies {
        public function find(string $id): ?RecommendationWaterbody
        {
            return null;
        }
    };
    $source = new class implements DailyFactSource {
        public function collect(DailyFactsRequest $request, GeoPoint $location): array
        {
            throw new LogicException('Must not be called');
        }
    };
    try {
        (new DailyFactCollector($waterbodies, [$source]))->collect(dailyRequest());
        test()->fail('Missing waterbody must fail');
    } catch (ApiException $error) {
        expect($error->errorCode)->toBe('not_found');
    }
});

it('rejects duplicate source ownership rather than overwriting evidence', function (): void {
    $waterbodies = new class implements RecommendationWaterbodies {
        public function find(string $id): ?RecommendationWaterbody
        {
            return new RecommendationWaterbody(new GeoPoint(60, 25), ['weather' => FactSection::missing('first')]);
        }
    };
    $source = new class implements DailyFactSource {
        public function collect(DailyFactsRequest $request, GeoPoint $location): array
        {
            return ['weather' => FactSection::missing('second')];
        }
    };
    (new DailyFactCollector($waterbodies, [$source]))->collect(dailyRequest());
})->throws(LogicException::class);


it('requires an explicit IANA timezone with daylight-saving rules', function (): void {
    dailyRequest('2026-10-25', '+02:00');
})->throws(InvalidArgumentException::class);
