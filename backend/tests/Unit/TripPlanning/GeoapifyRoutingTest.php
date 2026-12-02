<?php

declare(strict_types=1);

use App\Modules\TripPlanning\Infrastructure\Geoapify\GeoapifyFreeBudget;
use App\Modules\TripPlanning\Infrastructure\Geoapify\GeoapifyRoutes;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Providers\ProviderCallLimited;
use App\Shared\Contracts\Providers\ProviderLimitReason;
use App\Shared\Contracts\Providers\ProviderUnavailable;
use App\Shared\Contracts\Providers\TravelMode;
use Carbon\CarbonImmutable;
use Illuminate\Cache\ArrayStore;
use Illuminate\Cache\Repository;
use Illuminate\Http\Client\Factory;

function geoRoadFixture(float $distance = 1000, mixed $geometry = null): array
{
    return ['type' => 'FeatureCollection', 'features' => [['type' => 'Feature', 'properties' => ['distance' => $distance, 'distance_units' => 'meters', 'time' => 10.1, 'legs' => [['steps' => []]]],
        'geometry' => $geometry ?? ['type' => 'MultiLineString', 'coordinates' => [[[10, 50], [11, 51]]]]]]];
}

function geoRoadAdapter(Repository $cache, Factory $http): GeoapifyRoutes
{
    return new GeoapifyRoutes($http, new GeoapifyFreeBudget($cache, true), 'fixture-key');
}

beforeEach(function (): void {
    CarbonImmutable::setTestNow('2026-12-02T12:00:00Z');
});
afterEach(function (): void {
    CarbonImmutable::setTestNow();
});

it('migrates legacy attempts as credits and permits one settled routing overshoot then stops', function (): void {
    $cache = new Repository(new ArrayStore());
    $now = (float) CarbonImmutable::now()->format('U.u');
    $cache->put('geoapify:free-budget:attempts', array_fill(0, 2999, $now - 2), 86400);
    $http = new Factory();
    $http->preventStrayRequests();
    $http->fake(['*' => $http->response(geoRoadFixture(500000))]);
    $route = geoRoadAdapter($cache, $http)->route(new GeoPoint(50, 10), new GeoPoint(51, 11), TravelMode::Driving);
    expect($route->credits)->toBe(3)->and($route->geometry['type'])->toBe('MultiLineString');
    $state = $cache->get('geoapify:free-budget:credits-v2');
    expect(array_sum(array_column($state['events'], 'credits')))->toBe(3002)->and($state['pending'])->toBeNull();
    expect(fn() => new GeoapifyFreeBudget($cache, true)->reserve())->toThrow(ProviderCallLimited::class);
    $http->assertSentCount(1);
});

it('blocks all Geo operations while one routing request is in flight then settles actual credits', function (): void {
    $cache = new Repository(new ArrayStore());
    $http = new Factory();
    $http->preventStrayRequests();
    $http->fake(function () use ($cache, $http) {
        $second = new GeoapifyFreeBudget($cache, true);
        foreach ([fn() => $second->reserve(), fn() => $second->reserveRouting()] as $call) {
            try {
                $call();
                test()->fail('Concurrent admission must be blocked.');
            } catch (ProviderCallLimited $error) {
                expect($error->reason)->toBe(ProviderLimitReason::BudgetBusy);
            }
        }
        return $http->response(geoRoadFixture());
    });
    geoRoadAdapter($cache, $http)->route(new GeoPoint(50, 10), new GeoPoint(51, 11), TravelMode::Driving);
    new GeoapifyFreeBudget($cache, true)->reserve();
    $state = $cache->get('geoapify:free-budget:credits-v2');
    expect(array_sum(array_column($state['events'], 'credits')))->toBe(3);
});

it('keeps unknown charges conservative and never marks a failed routing attempt retryable', function (): void {
    $cache = new Repository(new ArrayStore());
    $http = new Factory();
    $http->preventStrayRequests();
    $http->fake(['*' => $http->response(['message' => 'SECRET_SENTINEL'], 500)]);
    try {
        geoRoadAdapter($cache, $http)->route(new GeoPoint(50, 10), new GeoPoint(51, 11), TravelMode::Driving);
        test()->fail('Expected a safe provider error.');
    } catch (ProviderUnavailable $error) {
        expect($error->retryable)->toBeFalse()->and($error->getPrevious())->toBeNull()->and($error->getMessage())->not->toContain('SENTINEL');
    }
    $state = $cache->get('geoapify:free-budget:credits-v2');
    expect(array_sum(array_column($state['events'], 'credits')))->toBe(3000)->and($state['pending'])->toBeNull();
    expect(fn() => new GeoapifyFreeBudget($cache, true)->reserve())->toThrow(ProviderCallLimited::class);
    $http->assertSentCount(1);
});

it('retains a crashed flight until its original rolling expiry without refund', function (): void {
    $cache = new Repository(new ArrayStore());
    new GeoapifyFreeBudget($cache, true)->reserveRouting();
    CarbonImmutable::setTestNow('2026-12-03T11:59:59Z');
    expect(fn() => new GeoapifyFreeBudget($cache, true)->reserve())->toThrow(ProviderCallLimited::class);
    CarbonImmutable::setTestNow('2026-12-03T12:00:00Z');
    new GeoapifyFreeBudget($cache, true)->reserve();
    expect(array_sum(array_column($cache->get('geoapify:free-budget:credits-v2')['events'], 'credits')))->toBe(1);
});

it('rejects malformed geometry while treating missing geometry as a distinct unknown', function (): void {
    $cache = new Repository(new ArrayStore());
    $http = new Factory();
    $http->preventStrayRequests();
    $http->fake(['*' => $http->response(geoRoadFixture(1000, ['type' => 'MultiLineString', 'coordinates' => [[[10, 50]]]]))]);
    expect(fn() => geoRoadAdapter($cache, $http)->route(new GeoPoint(50, 10), new GeoPoint(51, 11), TravelMode::Driving))->toThrow(ProviderUnavailable::class);
    expect(array_sum(array_column($cache->get('geoapify:free-budget:credits-v2')['events'], 'credits')))->toBe(3000);
});

it('keeps an unknown charge blocked even when earlier legacy credits roll out first', function (): void {
    $cache = new Repository(new ArrayStore());
    $now = (float) CarbonImmutable::now()->format('U.u');
    $cache->put('geoapify:free-budget:attempts', array_fill(0, 2999, $now - 86399), 86400);
    $budget = new GeoapifyFreeBudget($cache, true);
    $token = $budget->reserveRouting();
    $budget->settleRouting($token, null);
    CarbonImmutable::setTestNow('2026-12-02T12:00:02Z');
    expect(fn() => $budget->reserve())->toThrow(ProviderCallLimited::class);
    CarbonImmutable::setTestNow('2026-12-03T12:00:00Z');
    $budget->reserve();
    expect(array_sum(array_column($cache->get('geoapify:free-budget:credits-v2')['events'], 'credits')))->toBe(1);
});
