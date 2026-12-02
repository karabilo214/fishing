<?php

declare(strict_types=1);

use App\Modules\TripPlanning\Infrastructure\Geoapify\GeoapifyFreeBudget;
use App\Modules\TripPlanning\Infrastructure\Geoapify\GeoapifyPlaces;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Providers\ProviderUnavailable;
use Carbon\CarbonImmutable;
use Illuminate\Cache\ArrayStore;
use Illuminate\Cache\Repository;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Client\Factory;

function geoFixture(): array
{
    $http = new Factory();
    $http->preventStrayRequests();
    $cache = new Repository(new ArrayStore());
    return [$http, $cache, new GeoapifyPlaces($http, new GeoapifyFreeBudget($cache, true), 'fixture-key')];
}

afterEach(function (): void {
    CarbonImmutable::setTestNow();
});

it('keeps provider place coordinates timezone name and source attribution', function (): void {
    [$http, , $source] = geoFixture();
    $http->fake(['*' => $http->response(['results' => [['lat' => 61.0, 'lon' => 25.0, 'formatted' => 'Fixture', 'place_id' => 'record', 'timezone' => ['name' => 'Europe/Helsinki'], 'datasource' => ['attribution' => 'Source credit']]]])]);
    $place = $source->search('Fixture', 'en', 10)[0];
    expect($place->timezoneId)->toBe('Europe/Helsinki')->and($place->sourceRecordId)->toBe('record')
        ->and($place->attribution)->toContain('Geoapify', 'Source credit')->and($place->labelKind)->toBe('place_name');
    $http->assertSent(fn($request): bool => $request->hasHeader('x-api-key', 'fixture-key') && ! str_contains($request->url(), 'fixture-key'));
});

it('never derives timezone names from offsets or picks a disputed zone', function (): void {
    [$http, , $source] = geoFixture();
    $http->fake(['*' => $http->response(['lat' => 61, 'lon' => 25, 'timezones' => [['name' => 'Europe/Helsinki'], ['name' => 'Europe/Stockholm']]])]);
    expect($source->timezone(new GeoPoint(61, 25), 10))->toBeNull();
});

it('rejects malformed numeric coordinates without returning upstream data', function (): void {
    [$http, , $source] = geoFixture();
    $http->fake(['*' => $http->response(['results' => [['lat' => '61', 'lon' => 25, 'private' => 'sentinel']]])]);
    expect(fn() => $source->search('Private text', null, 10))->toThrow(ProviderUnavailable::class, 'Geoapify returned invalid coordinates.');
});

it('drops the upstream connection exception chain containing private query and key', function (): void {
    [$http, , $source] = geoFixture();
    $http->fake(fn() => throw new ConnectionException('https://api.geoapify.com?apiKey=SECRET_SENTINEL&text=PRIVATE_SENTINEL'));
    try {
        $source->search('PRIVATE_SENTINEL', null, 10);
        test()->fail('Expected a safe provider error.');
    } catch (ProviderUnavailable $error) {
        expect($error->getPrevious())->toBeNull()->and($error->getMessage())->not->toContain('SENTINEL')->and($error->retryable)->toBeTrue();
    }
});

it('marks upstream 4xx failures nonretryable without response payload', function (): void {
    [$http, , $source] = geoFixture();
    $http->fake(['*' => $http->response(['message' => 'SECRET_SENTINEL'], 403)]);
    try {
        $source->search('Private text', null, 10);
        test()->fail('Expected a safe provider error.');
    } catch (ProviderUnavailable $error) {
        expect($error->retryable)->toBeFalse()->and($error->getPrevious())->toBeNull()->and($error->getMessage())->not->toContain('SENTINEL');
    }
});

it('shares a rolling five request global second and 3000 attempt free day', function (): void {
    CarbonImmutable::setTestNow('2026-12-02T12:00:00Z');
    $cache = new Repository(new ArrayStore());
    $one = new GeoapifyFreeBudget($cache, true);
    $two = new GeoapifyFreeBudget($cache, true);
    for ($i = 0; $i < 5; $i++) {
        ($i % 2 === 0 ? $one : $two)->reserve();
    }
    expect(fn() => $two->reserve())->toThrow(ProviderUnavailable::class);
    CarbonImmutable::setTestNow('2026-12-02T12:00:01Z');
    $two->reserve();
    $now = (float) CarbonImmutable::now()->format('U.u');
    $dailyCache = new Repository(new ArrayStore());
    $dailyCache->put('geoapify:free-budget:attempts', array_fill(0, 3000, $now - 2), 86400);
    expect(fn() => new GeoapifyFreeBudget($dailyCache, true)->reserve())->toThrow(ProviderUnavailable::class);
});

it('fails closed when a production budget has no distributed Redis store', function (): void {
    $budget = new GeoapifyFreeBudget(new Repository(new ArrayStore()));
    expect(fn() => $budget->reserve())->toThrow(ProviderUnavailable::class);
});

it('does not forward the source key through redirects or debug output', function (): void {
    [$http, , $source] = geoFixture();
    $http->globalOptions(['allow_redirects' => true, 'verify' => false, 'debug' => true]);
    $http->fake(function ($request, array $options) use ($http) {
        expect($options['allow_redirects'])->toBeFalse()
            ->and($options['verify'])->toBeTrue()->and($options['debug'])->toBeFalse();
        return $http->response('', 302, ['Location' => 'https://other.example.test/']);
    });
    expect(fn() => $source->search('Fixture', 'en', 10))->toThrow(ProviderUnavailable::class);
    $http->assertSentCount(1);
});
