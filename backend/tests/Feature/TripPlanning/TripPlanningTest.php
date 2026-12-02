<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\TripPlanning\Application\Sync\TripDraftSyncEntity;
use App\Shared\Contracts\Sync\SyncAction;
use App\Shared\Contracts\Sync\SyncOperation;
use App\Shared\Contracts\Sync\SyncStatus;
use App\Shared\Contracts\TripPlanning\TripRoadRoutes;
use App\Shared\Contracts\Weather\ForecastWindowRequest;
use App\Shared\Contracts\Weather\ForecastWindowResult;
use App\Shared\Contracts\Weather\WeatherForecastWindows;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;

beforeEach(function (): void {
    Http::preventStrayRequests();
});

it('saves partial owner drafts without any external service and hides other owners', function (): void {
    $user = User::factory()->create();
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', ['email' => $user->email, 'password' => 'password', 'device' => device()])->json('data.access_token')));
    $saved = $this->postJson('/api/v1/trips', ['departure_date' => '2026-12-10'])->assertCreated();
    $id = $saved->json('data.id');
    $this->getJson('/api/v1/trips/' . $id)->assertOk()->assertJsonPath('data.input.departure_date', '2026-12-10');
    $this->putJson('/api/v1/trips/' . $id, ['planned_travel_seconds' => '3600'])->assertOk()->assertJsonPath('data.input.planned_travel_seconds', 3600);
    $user = User::factory()->create();
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', ['email' => $user->email, 'password' => 'password', 'device' => device()])->json('data.access_token')));
    $this->getJson('/api/v1/trips/' . $id)->assertNotFound();
    $this->putJson('/api/v1/trips/' . $id, [])->assertNotFound();
    $this->deleteJson('/api/v1/trips/' . $id)->assertNotFound();
    $this->getJson('/api/v1/trips')->assertOk()->assertJsonCount(0, 'data');
    Http::assertNothingSent();
});

it('allows guest partial preview with explicitly unavailable arrival but protects persistence', function (): void {
    $this->postJson('/api/v1/trips/preview', [])->assertOk()
        ->assertJsonPath('data.schema_version', 'trip-preview/v1')
        ->assertJsonPath('data.arrival.status', 'unavailable')
        ->assertJsonPath('data.after_arrival_forecast.status', 'unavailable');
    $this->postJson('/api/v1/trips', [])->assertUnauthorized();
    Http::assertNothingSent();
});

it('normalizes numeric manual duration and clips one exact weather issue after uncertain arrival', function (): void {
    app()->instance(TripRoadRoutes::class, new class implements TripRoadRoutes {
        public function estimate(App\Shared\Contracts\Providers\GeoPoint $origin, App\Shared\Contracts\Providers\GeoPoint $destination): array
        {
            return ['status' => 'available', 'duration_seconds' => 100, 'distance_m' => 1000.0, 'provider' => 'fixture', 'attribution' => 'test', 'fetched_at' => '2026-12-01T00:00:00Z'];
        }
    });
    $weather = new class implements WeatherForecastWindows {
        public int $calls = 0;
        public function window(ForecastWindowRequest $request): ForecastWindowResult
        {
            $this->calls++;
            return new ForecastWindowResult(['schema_version' => 'forecast-window/v1',
                'location' => ['latitude' => 61.0, 'longitude' => 25.0, 'precision_deg' => 0.01],
                'requested_period' => ['start_at' => ForecastWindowRequest::utc($request->startAt), 'end_at' => ForecastWindowRequest::utc($request->endAt), 'timezone' => $request->timezone],
                'collected_at' => '2026-12-01T00:00:00Z', 'availability' => 'no_samples',
                'horizon' => ['first_sample_at' => null, 'last_sample_at' => null], 'providers' => [], 'hours' => [], 'days' => [], 'missing_date_ranges' => []]);
        }
    };
    app()->instance(WeatherForecastWindows::class, $weather);
    $this->postJson('/api/v1/trips/preview', [
        'origin' => ['latitude' => 50, 'longitude' => 10, 'timezone' => 'Europe/Berlin'],
        'destination' => ['latitude' => 61, 'longitude' => 25, 'timezone' => 'Europe/Helsinki'],
        'departure_date' => '2026-03-29', 'planned_travel_seconds' => '3600',
        'stay' => ['start_date' => '2026-03-28', 'end_exclusive_date' => '2026-04-01'],
    ])->assertOk()->assertJsonPath('data.arrival.basis', 'manual')
        ->assertJsonPath('data.arrival.earliest_at', '2026-03-29T00:00:00Z')
        ->assertJsonPath('data.arrival.latest_exclusive_at', '2026-03-29T23:00:00Z')
        ->assertJsonPath('data.stay_forecast.window.requested_period.start_at', '2026-03-27T22:00:00Z')
        ->assertJsonPath('data.after_arrival_forecast.window.requested_period.start_at', '2026-03-29T00:00:00Z')
        ->assertJsonPath('data.after_arrival_forecast.uncertain_until_at', '2026-03-29T23:00:00Z');
    expect($weather->calls)->toBe(1);
    Http::assertNothingSent();
});

it('syncs trip inputs with owner isolation tombstones and optimistic conflict', function (): void {
    $owner = User::factory()->create();
    $other = User::factory()->create();
    $entity = app(TripDraftSyncEntity::class);
    $id = (string) Str::uuid();
    $op = fn(SyncAction $action, ?int $version, array $data = []) => new SyncOperation((string) Str::uuid(), 'trip_draft', $id, $action, $version, $data);
    $saved = $entity->apply($owner->id, $op(SyncAction::Upsert, null, ['draft' => ['departure_date' => '2026-12-10']]));
    expect($saved->status)->toBe(SyncStatus::Applied);
    expect($entity->apply($other->id, $op(SyncAction::Upsert, null))->code)->toBe('not_found');
    expect($entity->apply($owner->id, $op(SyncAction::Upsert, 0))->status)->toBe(SyncStatus::Conflict);
    $deleted = $entity->apply($owner->id, $op(SyncAction::Delete, $saved->version));
    expect($deleted->status)->toBe(SyncStatus::Applied)
        ->and($entity->changes($owner->id, 0, 100)[0]->deleted)->toBeTrue()
        ->and($entity->changes($other->id, 0, 100))->toBe([]);
});

it('uses the registered traffic unaware road provider and rounds fractional seconds upward', function (): void {
    config(['services.geoapify.api_key' => 'fixture-key', 'services.geoapify.mode' => 'authority']);
    app()->forgetInstance(App\Modules\TripPlanning\Infrastructure\Geoapify\GeoapifyRoutes::class);
    app()->instance(App\Modules\TripPlanning\Infrastructure\Geoapify\GeoapifyFreeBudget::class, new App\Modules\TripPlanning\Infrastructure\Geoapify\GeoapifyFreeBudget(new Illuminate\Cache\Repository(new Illuminate\Cache\ArrayStore()), true));
    Illuminate\Support\Facades\DB::table('data_providers')->where('id', 'geoapify-routing-v1')->update(['enabled' => true]);
    Http::fake(['api.geoapify.com/*' => Http::response(['type' => 'FeatureCollection', 'features' => [['type' => 'Feature', 'properties' => ['distance' => 12, 'distance_units' => 'meters', 'time' => 0.2], 'geometry' => null]]])]);
    $this->postJson('/api/v1/trips/preview', [
        'origin' => ['latitude' => 50, 'longitude' => 10, 'timezone' => 'Europe/Berlin'],
        'destination' => ['latitude' => 51, 'longitude' => 11, 'timezone' => null], 'departure_date' => '2026-12-10',
    ])->assertOk()->assertJsonPath('data.road.status', 'available')->assertJsonPath('data.road.duration_seconds', 1)
        ->assertJsonPath('data.arrival.status', 'unavailable');
    Http::assertSent(fn(Illuminate\Http\Client\Request $request): bool => $request['traffic'] === 'free_flow' && ! isset($request['departure_time']));
});

it('distinguishes known no route from an unavailable provider', function (): void {
    config(['services.geoapify.api_key' => 'fixture-key', 'services.geoapify.mode' => 'authority']);
    app()->forgetInstance(App\Modules\TripPlanning\Infrastructure\Geoapify\GeoapifyRoutes::class);
    app()->instance(App\Modules\TripPlanning\Infrastructure\Geoapify\GeoapifyFreeBudget::class, new App\Modules\TripPlanning\Infrastructure\Geoapify\GeoapifyFreeBudget(new Illuminate\Cache\Repository(new Illuminate\Cache\ArrayStore()), true));
    Illuminate\Support\Facades\DB::table('data_providers')->where('id', 'geoapify-routing-v1')->update(['enabled' => true]);
    Http::fake(['api.geoapify.com/*' => Http::response(['type' => 'FeatureCollection', 'features' => []])]);
    $draft = ['origin' => ['latitude' => 50, 'longitude' => 10], 'destination' => ['latitude' => 51, 'longitude' => 11]];
    $this->postJson('/api/v1/trips/preview', $draft)->assertOk()->assertJsonPath('data.road.status', 'no_route');
});

it('preserves source metadata and rebases delete intent without restoring a draft', function (): void {
    $owner = User::factory()->create();
    $entity = app(TripDraftSyncEntity::class);
    $id = (string) Str::uuid();
    $input = ['destination' => ['latitude' => 61, 'longitude' => 25, 'timezone' => null, 'label' => 'Fixture', 'source_id' => 'fixture', 'source_record_id' => '123', 'attribution' => 'Fixture source', 'selection' => 'search']];
    $create = $entity->apply($owner->id, new SyncOperation((string) Str::uuid(), 'trip_draft', $id, SyncAction::Upsert, null, ['draft' => $input]));
    expect($create->record['draft']['destination']['attribution'])->toBe('Fixture source');
    $deleted = $entity->apply($owner->id, new SyncOperation((string) Str::uuid(), 'trip_draft', $id, SyncAction::Upsert, $create->version, ['deleted' => true]));
    expect($deleted->record)->toBe(['deleted' => true]);
    $conflict = $entity->apply($owner->id, new SyncOperation((string) Str::uuid(), 'trip_draft', $id, SyncAction::Upsert, $create->version, ['deleted' => true]));
    expect($conflict->status)->toBe(SyncStatus::Conflict)->and($conflict->record)->toBe(['deleted' => true]);
});

it('retains arrival when weather is unavailable and leaves after-arrival unknown', function (): void {
    config(['services.google_maps.server_key' => '']);
    app()->forgetInstance(App\Shared\Infrastructure\Routing\GoogleRoutes::class);
    app()->instance(WeatherForecastWindows::class, new class implements WeatherForecastWindows {
        public function window(ForecastWindowRequest $request): ForecastWindowResult
        {
            throw new App\Shared\Exceptions\ApiException('weather_not_configured', 503, 'Unavailable');
        }
    });
    $this->postJson('/api/v1/trips/preview', [
        'origin' => ['latitude' => 50, 'longitude' => 10, 'timezone' => 'Europe/Berlin'],
        'destination' => ['latitude' => 61, 'longitude' => 25, 'timezone' => 'Europe/Helsinki'],
        'departure_date' => '2026-12-10', 'planned_travel_seconds' => 3600,
        'stay' => ['start_date' => '2026-12-10', 'end_exclusive_date' => '2026-12-12'],
    ])->assertOk()->assertJsonPath('data.arrival.status', 'available')
        ->assertJsonPath('data.stay_forecast.reason', 'weather_unavailable')
        ->assertJsonPath('data.after_arrival_forecast.status', 'unavailable');
    Http::assertNothingSent();
});

it('merges sync edits at top level preserving unrelated plan fields and allowing explicit clearing', function (): void {
    $owner = User::factory()->create();
    $entity = app(TripDraftSyncEntity::class);
    $id = (string) Str::uuid();
    $draft = ['origin' => ['latitude' => 50, 'longitude' => 10, 'attribution' => 'Old source'], 'destination' => ['latitude' => 61, 'longitude' => 25], 'departure_date' => '2026-12-10', 'stay' => ['start_date' => '2026-12-10', 'end_exclusive_date' => '2026-12-12']];
    $apply = fn(?int $version, array $input) => $entity->apply($owner->id, new SyncOperation((string) Str::uuid(), 'trip_draft', $id, SyncAction::Upsert, $version, ['draft' => $input]));
    $created = $apply(null, $draft);
    $changed = $apply($created->version, ['planned_travel_seconds' => '7200']);
    expect($changed->record['draft']['origin'])->toBe($draft['origin'])
        ->and($changed->record['draft']['departure_date'])->toBe('2026-12-10')
        ->and($changed->record['draft']['stay'])->toBe($draft['stay'])
        ->and($changed->record['draft']['planned_travel_seconds'])->toBe(7200);
    $replaced = $apply($changed->version, ['origin' => ['latitude' => 51, 'longitude' => 11], 'stay' => null]);
    expect($replaced->record['draft']['origin'])->toBe(['latitude' => 51, 'longitude' => 11])
        ->and($replaced->record['draft']['stay'])->toBeNull();
});

it('registers trip drafts in the public sync push pull protocol and keeps empty inputs as objects', function (): void {
    $user = User::factory()->create();
    $headers = bearer($this->postJson('/api/v1/auth/login', ['email' => $user->email, 'password' => 'password', 'device' => device()])->json('data.access_token'));
    $this->postJson('/api/v1/trips', [], $headers)->assertCreated()->assertJsonPath('data.input', []);
    $id = (string) Str::uuid();
    $operation = ['op_id' => (string) Str::uuid(), 'entity' => 'trip_draft', 'id' => $id, 'action' => 'upsert', 'data' => ['draft' => ['departure_date' => '2026-12-10']]];
    $this->postJson('/api/v1/sync/push', ['operations' => [$operation]], $headers)->assertOk()->assertJsonPath('data.results.0.status', 'applied');
    $response = $this->getJson('/api/v1/sync/pull?cursor=0', $headers)->assertOk();
    $changes = collect($response->json('data.changes'))->where('entity', 'trip_draft');
    expect($changes->firstWhere('id', $id)['data']['draft']['departure_date'])->toBe('2026-12-10');
    Http::assertNothingSent();
});
