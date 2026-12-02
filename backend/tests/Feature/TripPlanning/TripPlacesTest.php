<?php

declare(strict_types=1);

use App\Modules\TripPlanning\Infrastructure\Geoapify\GeoapifyFreeBudget;
use App\Modules\TripPlanning\Infrastructure\Geoapify\GeoapifyPlaces;
use Illuminate\Cache\ArrayStore;
use Illuminate\Cache\Repository;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Sleep;

beforeEach(function (): void {
    Http::preventStrayRequests();
    Sleep::fake();
    config(['services.geoapify.api_key' => 'fixture-key']);
    app()->forgetInstance(GeoapifyPlaces::class);
    app()->instance(GeoapifyFreeBudget::class, new GeoapifyFreeBudget(new Repository(new ArrayStore()), true));
});

it('keeps a keyed Geoapify source disabled until explicit registry activation', function (): void {
    $this->postJson('/api/v1/trips/places/search', ['text' => 'Fixture'])->assertStatus(503)->assertJsonPath('code', 'place_lookup_unavailable');
    Http::assertNothingSent();
    expect(DB::table('data_providers')->where('id', GeoapifyPlaces::ID)->value('daily_quota'))->toBe(3000);
});

it('returns guest search candidates with IANA identity and legal source credit', function (): void {
    DB::table('data_providers')->where('id', GeoapifyPlaces::ID)->update(['enabled' => true]);
    Http::fake(['api.geoapify.com/*' => Http::response(['results' => [['lat' => 61, 'lon' => 25, 'formatted' => 'Fixture', 'place_id' => '123', 'timezone' => ['name' => 'Europe/Helsinki'], 'datasource' => ['attribution' => 'Fixture attribution']]]])]);
    $this->postJson('/api/v1/trips/places/search', ['text' => 'Private fixture', 'language' => 'en'])->assertOk()
        ->assertJsonPath('data.places.0.point.latitude', 61)->assertJsonPath('data.places.0.timezone_id', 'Europe/Helsinki')
        ->assertJsonPath('data.places.0.selection', 'search')->assertJsonPath('data.places.0.source_record_id', '123');
    expect(DB::table('provider_usage')->where('provider_id', GeoapifyPlaces::ID)->sum('requests'))->toBe(1);
    expect(DB::table('provider_requests')->where('provider_id', GeoapifyPlaces::ID)->value('operation'))->toBe('search');
});

it('preserves map coordinates and resolves their own timezone independently of nearest address', function (): void {
    DB::table('data_providers')->where('id', GeoapifyPlaces::ID)->update(['enabled' => true]);
    Http::fake([
        'api.geoapify.com/v1/geocode/reverse*' => Http::response(['results' => [['lat' => 60, 'lon' => 24, 'formatted' => 'Nearby fixture', 'place_id' => 'nearby', 'timezone' => ['name' => 'Europe/Stockholm']]]]),
        'api.geoapify.com/v1/timezone*' => Http::response(['lat' => 61.1, 'lon' => 25.2, 'timezones' => [['name' => 'Europe/Helsinki']]]),
    ]);
    $this->postJson('/api/v1/trips/places/resolve', ['latitude' => 61.1, 'longitude' => 25.2])->assertOk()
        ->assertJsonPath('data.places.0.point', ['latitude' => 61.1, 'longitude' => 25.2])
        ->assertJsonPath('data.places.0.timezone_id', 'Europe/Helsinki')->assertJsonPath('data.places.0.label_kind', 'nearby_address');
    Http::assertSentCount(2);
    expect(DB::table('provider_usage')->where('provider_id', GeoapifyPlaces::ID)->sum('requests'))->toBe(2);
});

it('retains map point and source metadata when exact timezone is unavailable without retrying 4xx', function (): void {
    DB::table('data_providers')->where('id', GeoapifyPlaces::ID)->update(['enabled' => true]);
    Http::fake([
        'api.geoapify.com/v1/geocode/reverse*' => Http::response(['results' => [['formatted' => 'Nearby fixture']]]),
        'api.geoapify.com/v1/timezone*' => Http::response(['message' => 'SECRET_SENTINEL'], 403),
    ]);
    $this->postJson('/api/v1/trips/places/resolve', ['latitude' => 61, 'longitude' => 25])->assertOk()
        ->assertJsonPath('data.places.0.timezone_id', null)->assertJsonPath('data.places.0.point.latitude', 61);
    Http::assertSentCount(2);
    expect(json_encode(DB::table('provider_requests')->where('provider_id', GeoapifyPlaces::ID)->get()))->not->toContain('SENTINEL');
});

it('journals only safe connection failures without private URL chain', function (): void {
    DB::table('data_providers')->where('id', GeoapifyPlaces::ID)->update(['enabled' => true]);
    Http::fake(fn() => throw new ConnectionException('https://api.geoapify.com?apiKey=SECRET_SENTINEL&text=PRIVATE_SENTINEL'));
    $this->postJson('/api/v1/trips/places/search', ['text' => 'PRIVATE_SENTINEL'])->assertStatus(503);
    expect(json_encode(DB::table('provider_requests')->where('provider_id', GeoapifyPlaces::ID)->get()))->not->toContain('SENTINEL');
    expect(DB::table('provider_usage')->where('provider_id', GeoapifyPlaces::ID)->sum('requests'))->toBe(2);
});

it('validates explicit lookup input before spending source quota', function (): void {
    $this->postJson('/api/v1/trips/places/search', ['text' => ' '])->assertStatus(422);
    $this->postJson('/api/v1/trips/places/resolve', ['latitude' => 91, 'longitude' => 25])->assertStatus(422);
    Http::assertNothingSent();
});

it('journals locally limited calls as skipped without HTTP retry or an upstream circuit failure', function (bool $daily): void {
    Carbon\CarbonImmutable::setTestNow('2026-12-02T12:00:00Z');
    DB::table('data_providers')->where('id', GeoapifyPlaces::ID)->update(['enabled' => true]);
    $cache = new Repository(new ArrayStore());
    $now = (float) Carbon\CarbonImmutable::now('UTC')->format('U.u');
    $cache->put('geoapify:free-budget:attempts', array_fill(0, $daily ? 3000 : 5, $now - ($daily ? 2 : 0)), 86400);
    app()->instance(GeoapifyFreeBudget::class, new GeoapifyFreeBudget($cache, true));
    app()->forgetInstance(GeoapifyPlaces::class);
    for ($i = 0; $i < 6; $i++) {
        $this->postJson('/api/v1/trips/places/search', ['text' => 'Private fixture'])->assertStatus(503);
    }
    Http::assertNothingSent();
    expect(DB::table('provider_requests')->where('provider_id', GeoapifyPlaces::ID)->where('outcome', 'skipped')->where('reason', $daily ? 'quota' : 'rate_limit')->count())->toBe(6)
        ->and(DB::table('provider_usage')->where('provider_id', GeoapifyPlaces::ID)->sum('requests'))->toBe(0)
        ->and(DB::table('provider_usage')->where('provider_id', GeoapifyPlaces::ID)->sum('failures'))->toBe(0);
    // Clearing only the synthetic local budget permits a real call: no upstream circuit opened.
    $cache->forget('geoapify:free-budget:attempts');
    $cache->forget('geoapify:free-budget:credits-v2');
    Http::fake(['api.geoapify.com/*' => Http::response(['results' => []])]);
    $this->postJson('/api/v1/trips/places/search', ['text' => 'Fixture'])->assertOk();
    Http::assertSentCount(1);
})->with([true, false]);

afterEach(function (): void {
    Carbon\CarbonImmutable::setTestNow();
});
