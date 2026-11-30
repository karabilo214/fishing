<?php

declare(strict_types=1);

use App\Modules\Provider\Application\ProviderJournal;
use App\Modules\Provider\Application\ProviderRegistry;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Providers\ProviderCache;
use App\Shared\Contracts\Providers\ProviderCalls;
use App\Shared\Contracts\Providers\ProviderDefinition;
use App\Shared\Contracts\Providers\ProviderKind;
use App\Shared\Contracts\Providers\ProviderUnavailable;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Sleep;

const HELSINKI = [60.17, 24.94];
const BERLIN = [52.52, 13.40];

/** @param array<string, mixed> $overrides */
function routingProvider(string $id, int $priority, ?string $area = null, array $overrides = []): void
{
    DB::table('data_providers')->insert([
        'id' => $id, 'kind' => 'routing', 'name' => $id, 'licence' => 'test', 'attribution' => $id,
        'commercial_use' => true, 'cost_model' => 'free', 'priority' => $priority, 'enabled' => true,
        'max_attempts' => 1, 'created_at' => now(), 'updated_at' => now(), ...$overrides,
    ]);
    if ($area === null) {
        DB::table('provider_coverage')->insert(['provider_id' => $id]);
    } else {
        DB::statement('INSERT INTO provider_coverage (provider_id, area) VALUES (?, ST_Multi(ST_GeomFromText(?, 4326)))', [$id, $area]);
    }
}

function at(array $point): GeoPoint
{
    return new GeoPoint($point[0], $point[1]);
}

/** @return list<string> */
function outcomes(): array
{
    return DB::table('provider_requests')->orderBy('id')->get()
        ->map(static fn(object $r): string => "{$r->provider_id}:{$r->outcome}" . ($r->reason === null ? '' : ":{$r->reason}"))->all();
}

beforeEach(function (): void {
    Sleep::fake();
    // Only the fixtures below compete; seeded routing providers would take part otherwise.
    DB::table('data_providers')->where('kind', 'routing')->delete();
    routingProvider('route-a', 20);
    routingProvider('route-b', 10);
    routingProvider('route-fi', 50, 'POLYGON((19 59, 33 59, 33 70, 19 70, 19 59))');
    routingProvider('route-off', 1, null, ['enabled' => false]);
    routingProvider('route-nc', 1, null, ['commercial_use' => false]);
});

it('orders candidates by regional coverage, then priority, and drops unusable providers', function (): void {
    $ids = fn(array $point): array => array_map(static fn(ProviderDefinition $p): string => $p->id, app(ProviderRegistry::class)->candidates(ProviderKind::Routing, at($point)));

    expect($ids(HELSINKI))->toBe(['route-fi', 'route-b', 'route-a'])
        ->and($ids(BERLIN))->toBe(['route-b', 'route-a']);
});

it('falls back to the next provider and journals every attempt without coordinates', function (): void {
    $result = app(ProviderCalls::class)->call(ProviderKind::Routing, at(BERLIN), 'route', static function (ProviderDefinition $p): string {
        if ($p->id === 'route-b') {
            throw new ProviderUnavailable('down');
        }

        return "via {$p->id}";
    });

    expect($result->value)->toBe('via route-a')
        ->and($result->provider->id)->toBe('route-a')
        ->and(outcomes())->toBe(['route-b:failure:error', 'route-a:success'])
        ->and(DB::table('provider_usage')->where('provider_id', 'route-b')->first())->toMatchArray(['requests' => 1, 'failures' => 1])
        ->and(array_keys((array) DB::table('provider_requests')->first()))->not->toContain('latitude', 'longitude', 'lat', 'lon');
});

it('retries transient failures a bounded number of times with growing pauses', function (): void {
    DB::table('data_providers')->where('id', 'route-b')->update(['max_attempts' => 3]);
    $calls = 0;

    $result = app(ProviderCalls::class)->call(ProviderKind::Routing, at(BERLIN), 'route', static function (ProviderDefinition $p) use (&$calls): string {
        if ($p->id === 'route-b') {
            $calls++;
            throw new ProviderUnavailable('timeout', true);
        }

        return 'ok';
    });

    expect($calls)->toBe(3)->and($result->provider->id)->toBe('route-a');
    Sleep::assertSequence([Sleep::for(200)->milliseconds(), Sleep::for(400)->milliseconds()]);
});

it('does not retry permanent failures', function (): void {
    DB::table('data_providers')->where('id', 'route-b')->update(['max_attempts' => 3]);
    $calls = 0;
    app(ProviderCalls::class)->call(ProviderKind::Routing, at(BERLIN), 'route', static function (ProviderDefinition $p) use (&$calls): string {
        if ($p->id === 'route-b') {
            $calls++;
            throw new ProviderUnavailable('forbidden');
        }

        return 'ok';
    });

    expect($calls)->toBe(1);
});

it('opens the circuit after repeated failures and probes once after the cooldown', function (): void {
    config(['providers.circuit.failure_threshold' => 2, 'providers.circuit.cooldown_seconds' => 60]);
    $gateway = app(ProviderCalls::class);
    $healthy = false;
    $call = static function (ProviderDefinition $p) use (&$healthy): string {
        if ($p->id === 'route-b' && ! $healthy) {
            throw new ProviderUnavailable('down');
        }

        return $p->id;
    };

    $gateway->call(ProviderKind::Routing, at(BERLIN), 'route', $call);
    $gateway->call(ProviderKind::Routing, at(BERLIN), 'route', $call);
    expect($gateway->call(ProviderKind::Routing, at(BERLIN), 'route', $call)->value)->toBe('route-a')
        ->and(array_slice(outcomes(), -2))->toBe(['route-b:skipped:circuit_open', 'route-a:success']);

    $this->travel(61)->seconds();
    $healthy = true;
    expect($gateway->call(ProviderKind::Routing, at(BERLIN), 'route', $call)->value)->toBe('route-b')
        ->and($gateway->call(ProviderKind::Routing, at(BERLIN), 'route', $call)->value)->toBe('route-b');
});

it('skips a provider whose daily quota is used up', function (): void {
    DB::table('data_providers')->where('id', 'route-b')->update(['daily_quota' => 1]);
    $gateway = app(ProviderCalls::class);
    $call = static fn(ProviderDefinition $p): string => $p->id;

    expect($gateway->call(ProviderKind::Routing, at(BERLIN), 'route', $call)->value)->toBe('route-b')
        ->and($gateway->call(ProviderKind::Routing, at(BERLIN), 'route', $call)->value)->toBe('route-a')
        ->and(outcomes())->toContain('route-b:skipped:quota')
        ->and(DB::table('provider_usage')->where('provider_id', 'route-b')->first())->toMatchArray(['requests' => 1, 'skipped' => 1]);
});

it('limits candidates to the given adapters and reports when nobody delivers', function (): void {
    $gateway = app(ProviderCalls::class);

    expect($gateway->call(ProviderKind::Routing, at(BERLIN), 'route', static fn(ProviderDefinition $p): string => $p->id, ['route-a'])->value)
        ->toBe('route-a');
    expect(fn() => $gateway->call(ProviderKind::Routing, at(BERLIN), 'route', static fn(): never => throw new ProviderUnavailable('down')))
        ->toThrow(ProviderUnavailable::class, 'No routing provider could deliver.');
    expect(fn() => $gateway->call(ProviderKind::Elevation, at(BERLIN), 'elevation', static fn(): string => 'x'))
        ->toThrow(ProviderUnavailable::class);
});

it('prunes the request journal after the retention period', function (): void {
    app(ProviderCalls::class)->call(ProviderKind::Routing, at(BERLIN), 'route', static fn(ProviderDefinition $p): string => $p->id);
    $this->travel(31)->days();
    app(ProviderCalls::class)->call(ProviderKind::Routing, at(BERLIN), 'route', static fn(ProviderDefinition $p): string => $p->id);

    expect(app(ProviderJournal::class)->prune(30))->toBe(1)
        ->and(DB::table('provider_requests')->count())->toBe(1);
});

it('caches data per type with its TTL, including empty results', function (): void {
    $cache = app(ProviderCache::class);
    $fetches = 0;
    $fetch = static function () use (&$fetches): ?float {
        $fetches++;

        return null;
    };

    expect($cache->remember('elevation', '60.17:24.94', $fetch))->toBeNull()
        ->and($cache->remember('elevation', '60.17:24.94', $fetch))->toBeNull()
        ->and($fetches)->toBe(1);

    $this->travel(config('providers.cache_ttl.routing') + 1)->seconds();
    $cache->remember('routing', 'a', $fetch);
    $cache->remember('routing', 'a', $fetch);
    $this->travel(config('providers.cache_ttl.routing') + 1)->seconds();
    $cache->remember('routing', 'a', $fetch);
    expect($fetches)->toBe(3)
        ->and(fn() => $cache->remember('unknown', 'a', $fetch))->toThrow(InvalidArgumentException::class);
});

it('seeds the providers already in use with their rights', function (): void {
    expect(DB::table('data_providers')->where('id', 'met-norway-locationforecast-2.0')->first())
        ->toMatchObject(['kind' => 'weather', 'licence' => 'CC BY 4.0', 'commercial_use' => true, 'cost_model' => 'free'])
        ->and(app(ProviderRegistry::class)->candidates(ProviderKind::Bathymetry, at(HELSINKI))[0]->id)->toBe('syke-depth-areas')
        ->and(app(ProviderRegistry::class)->candidates(ProviderKind::Bathymetry, at(BERLIN)))->toBe([]);
});
