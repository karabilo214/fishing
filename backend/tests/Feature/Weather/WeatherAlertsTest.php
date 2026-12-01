<?php

declare(strict_types=1);

use Illuminate\Http\Client\Request as HttpRequest;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;

/** One CAP alert inside an FMI Atom entry. */
function capAlert(string $id, string $severity = 'Moderate', string $color = 'yellow', string $msgType = 'Alert', string $status = 'Actual', string $expires = '2026-12-01T22:00:00+02:00'): string
{
    $info = static fn(string $language, string $headline): string => "<info><language>{$language}</language><category>Met</category><event>Tuuli</event>"
        . "<urgency>Future</urgency><severity>{$severity}</severity><certainty>Likely</certainty>"
        . '<eventCode><valueName>profile</valueName><value>wind</value></eventCode>'
        . "<onset>2026-12-01T12:00:00+02:00</onset><expires>{$expires}</expires><headline>{$headline}</headline>"
        . '<description>Wind gusts 20 m/s.</description><web>https://en.ilmatieteenlaitos.fi/warnings</web>'
        . "<parameter><valueName>color</valueName><value>{$color}</value></parameter>"
        . '<area><areaDesc>Keski-Suomi</areaDesc><polygon>61.5,24.5 63.0,24.5 63.0,27.0 61.5,27.0 61.5,24.5</polygon></area></info>';

    return "<entry><id>{$id}</id><content type=\"text/xml\"><alert xmlns=\"urn:oasis:names:tc:emergency:cap:1.2\">"
        . "<identifier>{$id}</identifier><sender>fmi</sender><sent>2026-12-01T05:12:20+02:00</sent><status>{$status}</status>"
        . "<msgType>{$msgType}</msgType><scope>Public</scope>"
        . $info('fi-FI', 'Keltainen tuulivaroitus') . $info('en-GB', 'Yellow wind warning')
        . '</alert></content></entry>';
}

function fmiFeed(string ...$entries): string
{
    return '<?xml version="1.0" encoding="UTF-8"?><feed xmlns="http://www.w3.org/2005/Atom"><title>FMI warnings</title>' . implode('', $entries) . '</feed>';
}

/** @return array<string, mixed> */
function metAlerts(string $language, bool $withAlert = true): array
{
    $features = $withAlert ? [[
        'type' => 'Feature',
        'geometry' => ['type' => 'Polygon', 'coordinates' => [[[5.0, 60.0], [7.0, 60.0], [7.0, 61.0], [5.0, 61.0], [5.0, 60.0]]]],
        'properties' => [
            'id' => '2.49.0.1.578.0.1', 'event' => 'rainFlood', 'eventAwarenessName' => $language === 'en' ? 'Rain' : 'Regn',
            'awareness_level' => '3; orange; Severe', 'severity' => 'Severe', 'certainty' => 'Likely', 'status' => 'Actual', 'type' => 'Alert',
            'title' => $language === 'en' ? 'Rain, orange level, Vestland' : 'Regn, oransje nivå, Vestland',
            'description' => $language === 'en' ? '80 mm in 24 hours.' : '80 mm på 24 timer.',
            'consequences' => $language === 'en' ? 'Flooding of roads.' : 'Oversvømmelse av veier.',
            'instruction' => $language === 'en' ? 'Avoid streams.' : 'Unngå bekker.',
            'area' => 'Vestland',
        ],
        'when' => ['interval' => ['2026-12-01T06:00:00+00:00', '2026-12-02T06:00:00+00:00']],
    ]] : [];

    return ['type' => 'FeatureCollection', 'lang' => $language, 'features' => $features];
}

beforeEach(function (): void {
    Carbon::setTestNow('2026-12-01T12:00:00Z');
    configureMet(fmi: true);
});

afterEach(function (): void {
    Carbon::setTestNow();
});

it('stores official warnings as issued and returns the ones covering a point, most severe first', function (): void {
    Http::fake([
        'alerts.fmi.fi/*' => Http::response(fmiFeed(
            capAlert('urn:fmi:1'),
            capAlert('urn:fmi:2', 'Severe', 'orange'),
            capAlert('urn:fmi:cancelled', msgType: 'Cancel'),
            capAlert('urn:fmi:exercise', status: 'Exercise'),
        ), 200, ['Last-Modified' => 'Tue, 01 Dec 2026 03:12:21 GMT']),
        'api.met.no/weatherapi/metalerts/*' => fn(HttpRequest $r) => Http::response(metAlerts(str_contains($r->url(), 'lang=en') ? 'en' : 'no'), 200),
    ]);

    $this->artisan('weather-alerts:refresh')->assertSuccessful();

    expect(DB::table('weather_alerts')->where('provider_id', 'fmi-cap-warnings')->pluck('source_id')->sort()->values()->all())->toBe(['urn:fmi:1', 'urn:fmi:2']);
    $response = $this->getJson('/api/v1/weather/alerts?lat=62.24&lon=25.75')->assertOk();
    $first = $response->json('data.0');
    expect($response->json('data'))->toHaveCount(2)
        ->and($first['source_id'])->toBe('urn:fmi:2')
        ->and($first['severity'])->toBe('severe')
        ->and($first['level'])->toBe('orange')
        ->and($first['event'])->toBe('wind')
        ->and($first['texts']['en']['headline'])->toBe('Yellow wind warning')
        ->and($first['texts']['fi']['headline'])->toBe('Keltainen tuulivaroitus')
        ->and($first['onset'])->toBe('2026-12-01T10:00:00Z')
        ->and($first['attribution'])->toBe('Warnings: Finnish Meteorological Institute')
        ->and($response->json('meta.covered_by.0.id'))->toBe('fmi-cap-warnings');
    expect(DB::table('weather_alerts')->where('source_id', 'urn:fmi:1')->value('original'))->toContain('<identifier>urn:fmi:1</identifier>');

    $met = $this->getJson('/api/v1/weather/alerts?lat=60.5&lon=6.0')->assertOk()->json('data.0');
    expect($met['provider'])->toBe('met-norway-metalerts-2.0')
        ->and($met['level'])->toBe('orange')
        ->and($met['texts']['nb']['description'])->toBe('80 mm på 24 timer.')
        ->and($met['texts']['en']['consequences'])->toBe('Flooding of roads.')
        ->and($met['expires'])->toBe('2026-12-02T06:00:00Z');
    Http::assertSent(fn(HttpRequest $r): bool => str_contains($r->url(), 'metalerts') && $r->hasHeader('User-Agent', 'FishTactix/1.0 (+https://fishtactix.com)'));
});

it('tells a place without a warning service apart from a calm one', function (): void {
    Http::fake([
        'alerts.fmi.fi/*' => Http::response(fmiFeed(), 200),
        'api.met.no/weatherapi/metalerts/*' => Http::response(metAlerts('en', false), 200),
    ]);
    $this->artisan('weather-alerts:refresh')->assertSuccessful();

    $this->getJson('/api/v1/weather/alerts?lat=60.17&lon=24.94')->assertOk()
        ->assertJsonCount(0, 'data')->assertJsonPath('meta.covered_by.0.id', 'fmi-cap-warnings');
    // Tallinn and Stockholm: no service here, so the empty list says nothing about the weather.
    $this->getJson('/api/v1/weather/alerts?lat=59.44&lon=24.75')->assertOk()->assertJsonCount(0, 'meta.covered_by');
    $this->getJson('/api/v1/weather/alerts?lat=59.33&lon=18.07')->assertOk()->assertJsonCount(0, 'meta.covered_by');
});

it('drops warnings that ended or vanished from the feed and keeps the last set when a feed fails', function (): void {
    Http::fakeSequence('alerts.fmi.fi/*')
        ->push(fmiFeed(capAlert('urn:fmi:1'), capAlert('urn:fmi:old', expires: '2026-12-01T13:00:00+02:00')), 200)
        ->push(fmiFeed(capAlert('urn:fmi:3')), 200)
        ->push('', 500)
        ->push('', 500);
    Http::fake(['api.met.no/weatherapi/metalerts/*' => Http::response(metAlerts('en', false), 200)]);

    $this->artisan('weather-alerts:refresh')->assertSuccessful();
    // Ended at 11:00 UTC: stored but not shown.
    $this->getJson('/api/v1/weather/alerts?lat=62.24&lon=25.75')->assertJsonCount(1, 'data')->assertJsonPath('data.0.source_id', 'urn:fmi:1');

    $this->artisan('weather-alerts:refresh')->assertSuccessful();
    $this->getJson('/api/v1/weather/alerts?lat=62.24&lon=25.75')->assertJsonCount(1, 'data')->assertJsonPath('data.0.source_id', 'urn:fmi:3');

    Illuminate\Support\Sleep::fake();
    $this->artisan('weather-alerts:refresh')->assertFailed();
    $this->getJson('/api/v1/weather/alerts?lat=62.24&lon=25.75')->assertJsonCount(1, 'data')->assertJsonPath('data.0.source_id', 'urn:fmi:3');
});

it('reads an unchanged feed from the last copy after a 304', function (): void {
    Http::fakeSequence('alerts.fmi.fi/*')
        ->push(fmiFeed(capAlert('urn:fmi:1')), 200, ['Last-Modified' => 'Tue, 01 Dec 2026 03:12:21 GMT', 'ETag' => '"abc"'])
        ->push('', 304);
    Http::fake(['api.met.no/weatherapi/metalerts/*' => Http::response(metAlerts('en', false), 200)]);

    $this->artisan('weather-alerts:refresh')->assertSuccessful();
    $this->artisan('weather-alerts:refresh')->assertSuccessful();

    Http::assertSent(fn(HttpRequest $r): bool => str_contains($r->url(), 'alerts.fmi.fi') && $r->hasHeader('If-None-Match', '"abc"')
        && $r->hasHeader('If-Modified-Since', 'Tue, 01 Dec 2026 03:12:21 GMT'));
    expect(DB::table('weather_alerts')->where('provider_id', 'fmi-cap-warnings')->count())->toBe(1);
});

it('does not read MetAlerts until the MET Norway terms are accepted', function (): void {
    configureMet(null, true);
    Http::fake(['alerts.fmi.fi/*' => Http::response(fmiFeed(), 200)]);

    $this->artisan('weather-alerts:refresh')->assertSuccessful();

    Http::assertNotSent(fn(HttpRequest $r): bool => str_contains($r->url(), 'api.met.no'));
    $this->getJson('/api/v1/weather/alerts?lat=60.5&lon=6.0')->assertOk()->assertJsonCount(0, 'meta.covered_by');
});

it('validates coordinates', function (): void {
    $this->getJson('/api/v1/weather/alerts?lat=91&lon=0')->assertStatus(422);
});
