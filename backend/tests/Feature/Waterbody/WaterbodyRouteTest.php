<?php

declare(strict_types=1);

use App\Modules\Waterbody\Application\WaterbodyImporter;
use App\Modules\Waterbody\Application\WaterbodyRoutes;
use App\Modules\Waterbody\Domain\WaterbodyId;
use App\Modules\Waterbody\Infrastructure\Google\GoogleRoutes;
use Illuminate\Http\Client\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Sleep;

/** A square lake of 0.1° with its south-west corner at (24.0, 61.0). */
function routeLake(): string
{
    return json_encode([
        'type' => 'Feature',
        'geometry' => ['type' => 'Polygon', 'coordinates' => [[[24.0, 61.0], [24.1, 61.0], [24.1, 61.1], [24.0, 61.1], [24.0, 61.0]]]],
        'properties' => [
            'source' => 'hydrolakes-v10', 'source_id' => 'route-lake', 'name' => null, 'country_code' => 'FI', 'country_name' => 'Finland',
            'kind' => 'lake', 'area_m2' => 50000000.0, 'shore_length_m' => 40000.0, 'volume_m3' => null, 'volume_status' => null,
            'depth_avg_m' => null, 'depth_avg_status' => null, 'elevation_m' => 90.0,
        ],
    ], JSON_THROW_ON_ERROR);
}

beforeEach(function (): void {
    Sleep::fake();
    config(['services.google_maps.server_key' => 'test-key']);
    app(WaterbodyImporter::class)->import([routeLake()]);
    $this->lake = WaterbodyId::for('hydrolakes-v10', 'route-lake');
});

it('routes from an approximate start to the nearest shore point', function (): void {
    Http::fake(['routes.googleapis.com/*' => Http::response(['routes' => [['distanceMeters' => 12345, 'duration' => '900s']]])]);

    // 0.2° north of the lake, given with more precision than the server keeps.
    $this->getJson("/api/v1/waterbodies/{$this->lake}/route?lat=61.30456&lon=24.05123")->assertOk()
        ->assertJsonPath('data.mode', 'driving')
        ->assertJsonPath('data.route', ['distance_m' => 12345, 'duration_s' => 900])
        ->assertJsonPath('data.provider', 'google-routes-v2')
        ->assertJsonPath('data.attribution', 'Google');

    Http::assertSent(function (Request $request): bool {
        $origin = $request['origin']['location']['latLng'];
        $destination = $request['destination']['location']['latLng'];

        return $request->hasHeader('X-Goog-Api-Key', 'test-key')
            && $request->hasHeader('X-Goog-FieldMask', 'routes.distanceMeters,routes.duration')
            && $request['travelMode'] === 'DRIVE' && $request['routingPreference'] === 'TRAFFIC_UNAWARE'
            // The start leaves the server rounded to 0.01°.
            && $origin === ['latitude' => 61.3, 'longitude' => 24.05]
            // The destination is the northern shore, not the centre.
            && abs($destination['latitude'] - 61.1) < 1e-6 && abs($destination['longitude'] - 24.05) < 1e-6;
    });

    // The same cell and mode are answered from the cache.
    $this->getJson("/api/v1/waterbodies/{$this->lake}/route?lat=61.302&lon=24.049")->assertOk();
    Http::assertSentCount(1);
    expect(DB::table('provider_usage')->where('provider_id', 'google-routes-v2')->value('requests'))->toBe(1);
});

it('asks nobody when the start is on the water', function (): void {
    Http::fake();

    $this->getJson("/api/v1/waterbodies/{$this->lake}/route?lat=61.05&lon=24.05")->assertOk()
        ->assertJsonPath('data.route', ['distance_m' => 0, 'duration_s' => 0])
        ->assertJsonPath('data.provider', null);
    Http::assertNothingSent();
});

it('walks without a routing preference and reports a missing route as null', function (): void {
    Http::fake(['routes.googleapis.com/*' => Http::response([])]);

    $this->getJson("/api/v1/waterbodies/{$this->lake}/route?lat=61.3&lon=24.05&mode=walking")->assertOk()
        ->assertJsonPath('data.mode', 'walking')
        ->assertJsonPath('data.route', null);
    Http::assertSent(fn(Request $request): bool => $request['travelMode'] === 'WALK' && ! isset($request['routingPreference']));
});

it('says so when no routing provider is configured', function (): void {
    config(['services.google_maps.server_key' => '']);
    app()->forgetInstance(GoogleRoutes::class);
    app()->forgetInstance(WaterbodyRoutes::class);

    $this->getJson("/api/v1/waterbodies/{$this->lake}/route?lat=61.3&lon=24.05")
        ->assertStatus(503)->assertJsonPath('code', 'route_not_configured');
});

it('fails clearly when the provider refuses', function (): void {
    Http::fake(['routes.googleapis.com/*' => Http::response(['error' => ['code' => 403]], 403)]);
    $this->getJson("/api/v1/waterbodies/{$this->lake}/route?lat=61.3&lon=24.05")
        ->assertStatus(503)->assertJsonPath('code', 'route_provider_unavailable');
    // A refused key is not retried.
    Http::assertSentCount(1);
});

it('validates the start and mode and knows only existing waterbodies', function (): void {
    $this->getJson("/api/v1/waterbodies/{$this->lake}/route?lat=91&lon=24")->assertStatus(422);
    $this->getJson("/api/v1/waterbodies/{$this->lake}/route?lat=61.3&lon=24&mode=flying")->assertStatus(422);
    $this->getJson('/api/v1/waterbodies/' . WaterbodyId::for('hydrolakes-v10', 'missing') . '/route?lat=61.3&lon=24')->assertNotFound();
});

it('routes to the selected river section and caches different sections separately', function (): void {
    $feature = json_decode(routeLake(), true, flags: JSON_THROW_ON_ERROR);
    $feature['properties'] = [
        ...$feature['properties'], 'source_id' => 'long-river', 'kind' => 'river', 'area_m2' => null,
    ];
    $feature['geometry'] = ['type' => 'LineString', 'coordinates' => [[24,61],[25,61]]];
    app(WaterbodyImporter::class)->import([json_encode($feature, JSON_THROW_ON_ERROR)]);
    $river = WaterbodyId::for('hydrolakes-v10', 'long-river');
    Http::fake(['routes.googleapis.com/*' => Http::response(['routes' => [['distanceMeters' => 15000, 'duration' => '900s']]])]);
    $this->getJson("/api/v1/waterbodies/{$river}/route?lat=61.3&lon=24.05&destination_lat=61&destination_lon=24.2")->assertOk();
    $this->getJson("/api/v1/waterbodies/{$river}/route?lat=61.3&lon=24.05&destination_lat=61&destination_lon=24.8")->assertOk();
    Http::assertSentCount(2);
    Http::assertSent(fn(Request $request): bool => $request['destination']['location']['latLng']['longitude'] === 24.2);
    Http::assertSent(fn(Request $request): bool => $request['destination']['location']['latLng']['longitude'] === 24.8);
    $this->getJson("/api/v1/waterbodies/{$river}/route?lat=61.3&lon=24.05&destination_lat=50&destination_lon=30")->assertNotFound();
    $this->getJson("/api/v1/waterbodies/{$river}/route?lat=61.3&lon=24.05&destination_lat=61")->assertStatus(422);
    Http::assertSentCount(2);
});
