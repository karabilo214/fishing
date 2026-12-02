<?php

declare(strict_types=1);

use App\Modules\TripPlanning\Infrastructure\Geoapify\GeoapifyFreeBudget;
use App\Modules\TripPlanning\Infrastructure\Geoapify\GeoapifyRoutes;
use App\Modules\TripPlanning\Infrastructure\Proxy\GeoAuthority;
use Illuminate\Cache\ArrayStore;
use Illuminate\Cache\Repository;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;

function routingFlowFixture(): array
{
    return ['type' => 'FeatureCollection', 'features' => [['type' => 'Feature', 'properties' => ['distance' => 1234, 'distance_units' => 'meters', 'time' => 100.1,
        'legs' => [['steps' => [['surface' => 'paved', 'traversability' => 'both']]]]],
        'geometry' => ['type' => 'MultiLineString', 'coordinates' => [[[10, 50], [11, 51]]]]]]];
}

function roadFlowInput(float $latitude = 50.0): array
{
    return ['origin' => ['latitude' => $latitude, 'longitude' => 10], 'destination' => ['latitude' => 51, 'longitude' => 11]];
}

beforeEach(function (): void {
    Http::preventStrayRequests();
    config(['services.geoapify.api_key' => 'fixture-key', 'services.geoapify.mode' => 'authority', 'services.geoapify.proxy_base_url' => null]);
    app()->forgetInstance(GeoapifyRoutes::class);
    app()->forgetInstance(GeoAuthority::class);
    $this->geoCredits = new Repository(new ArrayStore());
    app()->instance(GeoapifyFreeBudget::class, new GeoapifyFreeBudget($this->geoCredits, true));
    DB::table('data_providers')->whereIn('id', ['geoapify-geocoding-v1', GeoapifyRoutes::ID])->update(['enabled' => true]);
});

it('returns one canonical routing answer and cache hits do not debit credits', function (): void {
    Http::fake(['api.geoapify.com/v1/routing*' => Http::response(routingFlowFixture())]);
    $this->postJson('/api/v1/trips/route', roadFlowInput())->assertOk()->assertJsonPath('data.status', 'available')
        ->assertJsonPath('data.provider', GeoapifyRoutes::ID)->assertJsonPath('data.duration_seconds', 101)
        ->assertJsonPath('data.geometry.type', 'MultiLineString')->assertJsonPath('data.geometry_status', 'available')
        ->assertJsonPath('data.usage.credits', 2)->assertJsonPath('data.usage.budget_policy', 'soft_actual_cost');
    $this->postJson('/api/v1/trips/route', roadFlowInput())->assertOk();
    Http::assertSentCount(1);
    expect(array_sum(array_column($this->geoCredits->get('geoapify:free-budget:credits-v2')['events'], 'credits')))->toBe(2);
    Http::assertSent(fn($request): bool => $request['details'] === 'route_details' && ! isset($request['avoid']) && $request['waypoints'] === '50,10|51,11');
});

it('isolates exact route contexts without coarse-coordinate cache reuse', function (): void {
    Http::fake(['api.geoapify.com/v1/routing*' => Http::response(routingFlowFixture())]);
    $this->postJson('/api/v1/trips/route', roadFlowInput(50.0001))->assertOk();
    $this->postJson('/api/v1/trips/route', roadFlowInput(50.0002))->assertOk();
    Http::assertSentCount(2);
});

it('shares credits between place lookup and routing while rejecting a known impassable result', function (): void {
    $fixture = routingFlowFixture();
    $fixture['features'][0]['properties']['legs'][0]['steps'][0]['surface'] = 'impassable';
    Http::fake(['api.geoapify.com/v1/geocode/search*' => Http::response(['results' => []]), 'api.geoapify.com/v1/routing*' => Http::response($fixture)]);
    $this->postJson('/api/v1/trips/places/search', ['text' => 'Fixture'])->assertOk();
    $this->postJson('/api/v1/trips/route', roadFlowInput())->assertOk()->assertJsonPath('data.status', 'unavailable')
        ->assertJsonPath('data.geometry', null)->assertJsonPath('data.geometry_reason', 'known_impassable');
    expect(array_sum(array_column($this->geoCredits->get('geoapify:free-budget:credits-v2')['events'], 'credits')))->toBe(3);
});

it('does not retry ambiguous routing failures even if the registry attempt count is raised', function (): void {
    DB::table('data_providers')->where('id', GeoapifyRoutes::ID)->update(['max_attempts' => 3]);
    Http::fake(['api.geoapify.com/v1/routing*' => Http::response(['message' => 'SECRET_SENTINEL'], 500)]);
    $this->postJson('/api/v1/trips/route', roadFlowInput())->assertOk()->assertJsonPath('data.status', 'unavailable');
    Http::assertSentCount(1);
    expect(array_sum(array_column($this->geoCredits->get('geoapify:free-budget:credits-v2')['events'], 'credits')))->toBe(3000);
    expect(json_encode(DB::table('provider_requests')->where('provider_id', GeoapifyRoutes::ID)->get()))->not->toContain('SENTINEL');
});

it('keeps a missing geometry distinct from no route', function (): void {
    $fixture = routingFlowFixture();
    unset($fixture['features'][0]['geometry']);
    Http::fake(['api.geoapify.com/v1/routing*' => Http::response($fixture)]);
    $this->postJson('/api/v1/trips/route', roadFlowInput())->assertOk()->assertJsonPath('data.status', 'available')
        ->assertJsonPath('data.geometry_status', 'unavailable')->assertJsonPath('data.geometry_reason', 'missing_geometry');
});

it('proxies canonical road answers without vendor fallback or local credit debit', function (): void {
    config(['services.geoapify.mode' => 'proxy', 'services.geoapify.proxy_base_url' => 'https://authority.test', 'app.url' => 'https://local.test']);
    $road = ['status' => 'available', 'distance_m' => 1234, 'duration_seconds' => 101, 'provider' => GeoapifyRoutes::ID, 'attribution' => 'Powered by Geoapify', 'fetched_at' => '2026-12-02T12:00:00Z',
        'geometry' => routingFlowFixture()['features'][0]['geometry'], 'geometry_status' => 'available', 'geometry_reason' => null,
        'usage' => ['credits' => 2, 'budget_policy' => 'soft_actual_cost', 'charge_status' => 'settled']];
    Http::fake(['authority.test/*' => Http::response(['data' => $road])]);
    $this->postJson('/api/v1/trips/route', roadFlowInput())->assertOk()->assertJsonPath('data.usage.budget_policy', 'soft_actual_cost');
    Http::assertSentCount(1);
    Http::assertSent(fn($request): bool => $request->hasHeader('X-FishTactix-Geo-Hop', '1') && ! $request->hasHeader('x-api-key') && ! $request->hasHeader('Authorization'));
    expect($this->geoCredits->get('geoapify:free-budget:credits-v2'))->toBeNull();
});

it('never retries or falls back when a proxy request has an ambiguous connection failure', function (): void {
    config(['services.geoapify.mode' => 'proxy', 'services.geoapify.proxy_base_url' => 'https://authority.test', 'app.url' => 'https://local.test']);
    $count = 0;
    Http::fake(function () use (&$count): void {
        $count++;
        throw new ConnectionException('SECRET_SENTINEL');
    });
    $this->postJson('/api/v1/trips/route', roadFlowInput())->assertOk()->assertJsonPath('data.geometry_reason', 'authority_unavailable');
    expect($count)->toBe(1)->and($this->geoCredits->get('geoapify:free-budget:credits-v2'))->toBeNull();
});

it('rejects insecure proxy configuration and forwarding loops without vendor fallback', function (): void {
    config(['services.geoapify.mode' => 'proxy', 'services.geoapify.proxy_base_url' => 'http://authority.test']);
    $this->postJson('/api/v1/trips/route', roadFlowInput())->assertOk()->assertJsonPath('data.status', 'unavailable');
    $this->postJson('/api/v1/trips/places/search', ['text' => 'Fixture'], ['X-FishTactix-Geo-Hop' => '1'])->assertStatus(503);
    Http::assertNothingSent();
});

it('preserves authority place identity and exact map point without local vendor usage', function (): void {
    config(['services.geoapify.mode' => 'proxy', 'services.geoapify.proxy_base_url' => 'https://authority.test', 'app.url' => 'https://local.test']);
    $place = ['point' => ['latitude' => 50.1, 'longitude' => 10.2], 'label' => 'Nearby fixture', 'label_kind' => 'nearby_address', 'timezone_id' => 'Europe/Berlin',
        'source_id' => 'geoapify-geocoding-v1', 'source_record_id' => 'source-record', 'attribution' => 'Powered by Geoapify', 'selection' => 'map'];
    Http::fake(['authority.test/*' => Http::response(['data' => ['places' => [$place]]])]);
    $this->postJson('/api/v1/trips/places/resolve', ['latitude' => 50.1, 'longitude' => 10.2])->assertOk()
        ->assertJsonPath('data.places.0', $place);
    Http::assertSentCount(1);
    expect($this->geoCredits->get('geoapify:free-budget:credits-v2'))->toBeNull();
});

it('rejects malformed authority geometry without falling back to a vendor', function (): void {
    config(['services.geoapify.mode' => 'proxy', 'services.geoapify.proxy_base_url' => 'https://authority.test', 'app.url' => 'https://local.test']);
    $road = ['status' => 'available', 'distance_m' => 1234, 'duration_seconds' => 101, 'provider' => GeoapifyRoutes::ID, 'attribution' => 'Geoapify', 'fetched_at' => '2026-12-02T12:00:00Z',
        'geometry' => ['type' => 'MultiLineString', 'coordinates' => [[[10, 91], [11, 51]]]], 'geometry_status' => 'available', 'geometry_reason' => null,
        'usage' => ['credits' => 2, 'budget_policy' => 'soft_actual_cost', 'charge_status' => 'settled']];
    Http::fake(['authority.test/*' => Http::response(['data' => $road])]);
    $this->postJson('/api/v1/trips/route', roadFlowInput())->assertOk()->assertJsonPath('data.status', 'unavailable')->assertJsonPath('data.geometry', null);
    Http::assertSentCount(1);
    expect($this->geoCredits->get('geoapify:free-budget:credits-v2'))->toBeNull();
});
