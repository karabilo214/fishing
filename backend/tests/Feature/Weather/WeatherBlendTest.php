<?php

declare(strict_types=1);

use App\Modules\Weather\Application\WeatherSamples;
use App\Modules\Weather\Domain\ForecastBlend;
use App\Modules\Weather\Domain\ProviderForecast;
use App\Modules\Weather\Domain\WeatherHour;
use App\Modules\Weather\Domain\WeatherQuality;
use Illuminate\Http\Client\Request as HttpRequest;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Schema;

/**
 * FMI WFS "simple" answer: one member per parameter and hour.
 *
 * @param array<string, float|string> $values parameter => value for every hour
 */
function fmiResponse(string $start = '2026-11-30T10:00:00Z', int $hours = 6, array $values = []): string
{
    $values += [
        'Temperature' => 4.5, 'Pressure' => 1002.0, 'WindSpeedMS' => 6.0, 'WindDirection' => 315.0,
        'HourlyMaximumGust' => 9.5, 'Humidity' => 91.0, 'TotalCloudCover' => 100.0,
        'Precipitation1h' => 1.2, 'ProbabilityThunderstorm' => 3.0,
    ];
    $members = '';
    for ($i = 0; $i < $hours; $i++) {
        $time = gmdate('Y-m-d\TH:i:s\Z', strtotime($start) + $i * 3600);
        foreach ($values as $name => $value) {
            $members .= '<wfs:member><BsWfs:BsWfsElement><BsWfs:Location><gml:Point><gml:pos>61.00 25.00</gml:pos></gml:Point></BsWfs:Location>'
                . "<BsWfs:Time>{$time}</BsWfs:Time><BsWfs:ParameterName>{$name}</BsWfs:ParameterName><BsWfs:ParameterValue>{$value}</BsWfs:ParameterValue></BsWfs:BsWfsElement></wfs:member>";
        }
    }

    return '<?xml version="1.0" encoding="UTF-8"?><wfs:FeatureCollection timeStamp="2026-11-30T11:05:00Z" '
        . 'xmlns:wfs="http://www.opengis.net/wfs/2.0" xmlns:gml="http://www.opengis.net/gml/3.2" xmlns:BsWfs="http://xml.fmi.fi/schema/wfs/2.0">'
        . $members . '</wfs:FeatureCollection>';
}

function hourAt(string $time, ?float $speed, ?float $direction, ?float $pressure = null, ?string $symbol = null): WeatherHour
{
    return new WeatherHour(new DateTimeImmutable($time), null, $pressure, $speed, null, $direction, null, null, null, null, $symbol);
}

function sourceOf(string $id, WeatherHour ...$hours): ProviderForecast
{
    return new ProviderForecast($id, 'CC BY 4.0', $id, new DateTimeImmutable('2026-11-30T09:00:00Z'), null, array_values($hours));
}

beforeEach(function (): void {
    Carbon::setTestNow('2026-11-30T12:20:00Z');
    configureMet(fmi: true);
});

afterEach(function (): void {
    Carbon::setTestNow();
});

it('averages MET Norway and FMI hour by hour and shows where they disagree', function (): void {
    Http::fake([
        'api.met.no/*' => Http::response(metResponse(), 200, ['Expires' => now()->addMinutes(10)->toRfc7231String()]),
        'opendata.fmi.fi/*' => Http::response(fmiResponse(), 200),
    ]);

    $data = $this->getJson('/api/v1/weather/forecast?lat=61&lon=25')->assertOk()->json('data');

    $current = $data['current'];
    // MET 2.5 °C and 1002 hPa at 12:00, FMI 4.5 °C and 1002 hPa.
    expect($current['time'])->toBe('2026-11-30T12:00:00Z')
        ->and($current['sources'])->toBe(['met-norway-locationforecast-2.0', 'fmi-open-data-forecast'])
        ->and($current['air_temperature_k'])->toEqualWithDelta(276.65, 1e-9)
        ->and($current['spread']['air_temperature_k'])->toEqualWithDelta(2.0, 1e-9)
        ->and($current['wind_speed_m_s'])->toEqualWithDelta(5.0, 1e-9)
        // 225° at 4 m/s and 315° at 6 m/s: the mean vector, not the mean angle.
        ->and($current['wind_direction_deg'])->toEqualWithDelta(225.0 + rad2deg(atan2(6.0, 4.0)), 1e-6)
        ->and($current['spread']['wind_direction_deg'])->toEqualWithDelta(90.0, 1e-9)
        // FMI precipitation of the hour ending 13:00 belongs to the hour starting 12:00.
        ->and($current['precipitation_next_hour_m'])->toEqualWithDelta((0.0004 + 0.0012) / 2, 1e-12)
        ->and($current['symbol'])->toBe('cloudy')
        ->and($data['provider']['attribution'])->toBe('Weather data from MET Norway; Weather data from the Finnish Meteorological Institute')
        ->and($data['providers'])->toHaveCount(2)
        ->and($data['updated_at'])->toBe('2026-11-30T09:30:00Z');
    Http::assertSent(fn(HttpRequest $r): bool => str_contains($r->url(), 'opendata.fmi.fi') && str_contains($r->url(), 'latlon=61.00%2C25.00'));
});

it('keeps the last FMI hour without precipitation instead of inventing it', function (): void {
    Http::fake(['opendata.fmi.fi/*' => Http::response(fmiResponse(), 200)]);
    configureMet(null, true);

    $hours = $this->getJson('/api/v1/weather/forecast?lat=61&lon=25')->assertOk()->json('data.hours');

    expect(end($hours)['precipitation_next_hour_m'])->toBeNull()
        ->and($hours[0]['sources'])->toBe(['fmi-open-data-forecast'])
        ->and($hours[0]['spread'])->toBe([]);
});

it('drops impossible values to unknown and keeps the rest', function (): void {
    Http::fake([
        'api.met.no/*' => Http::response(metResponse(), 200),
        'opendata.fmi.fi/*' => Http::response(fmiResponse(values: ['Temperature' => 95.0, 'Humidity' => 'NaN']), 200),
    ]);

    $current = $this->getJson('/api/v1/weather/forecast?lat=61&lon=25')->assertOk()->json('data.current');

    expect($current['air_temperature_k'])->toEqualWithDelta(275.65, 1e-9)
        ->and($current['spread'])->not->toHaveKey('air_temperature_k')
        ->and($current['relative_humidity'])->toEqualWithDelta(0.81, 1e-9)
        ->and(DB::table('weather_source_samples')->where('provider_id', 'fmi-open-data-forecast')->max('rejected'))->toBe(1);
});

it('answers with MET Norway alone when FMI fails', function (): void {
    Http::fake([
        'api.met.no/*' => Http::response(metResponse(), 200),
        'opendata.fmi.fi/*' => Http::response('<ExceptionReport/>', 400),
    ]);

    $data = $this->getJson('/api/v1/weather/forecast?lat=61&lon=25')->assertOk()->json('data');

    expect($data['current']['sources'])->toBe(['met-norway-locationforecast-2.0'])
        ->and($data['provider']['id'])->toBe('met-norway-locationforecast-2.0');
});

it('does not ask FMI outside its forecast area', function (): void {
    Http::fake(['api.met.no/*' => Http::response(metResponse(), 200)]);

    $this->getJson('/api/v1/weather/forecast?lat=55.75&lon=37.62')->assertOk()->assertJsonPath('data.provider.id', 'met-norway-locationforecast-2.0');

    Http::assertNotSent(fn(HttpRequest $r): bool => str_contains($r->url(), 'opendata.fmi.fi'));
});

it('stores the original values once per issue on a 0.1 degree cell without the user', function (): void {
    Http::fake([
        'api.met.no/*' => Http::response(metResponse(), 200, ['Expires' => now()->addMinutes(10)->toRfc7231String()]),
        'opendata.fmi.fi/*' => Http::response(fmiResponse(), 200),
    ]);

    $this->getJson('/api/v1/weather/forecast?lat=61.034&lon=25.021')->assertOk();
    $this->getJson('/api/v1/weather/forecast?lat=61.041&lon=24.987')->assertOk();

    $rows = DB::table('weather_source_samples')->orderBy('provider_id')->orderBy('valid_time')->get();
    $met = $rows->where('provider_id', 'met-norway-locationforecast-2.0');
    // Hours 12:00–15:00 are in the 48 h horizon; 10:00 and 11:00 are past.
    expect($met)->toHaveCount(4)
        ->and($rows->pluck('cell')->unique()->all())->toBe(['61.0,25.0'])
        ->and($met->first()->lead_hours)->toBe(3)
        ->and(json_decode($met->first()->values, true))->toMatchArray(['symbol' => 'cloudy', 'wind_direction_deg' => 225])
        ->and(Schema::getColumnListing('weather_source_samples'))->not->toContain('user_id');

    expect(app(WeatherSamples::class)->prune(new DateTimeImmutable('2027-01-15T00:00:00Z')))->toBe($rows->count())
        ->and(DB::table('weather_source_samples')->count())->toBe(0);
});

it('averages the wind direction as a vector across north', function (): void {
    $blend = ForecastBlend::of([
        sourceOf('a', hourAt('2026-11-30T12:00:00Z', 5.0, 350.0, 100_000.0, 'rain')),
        sourceOf('b', hourAt('2026-11-30T12:00:00Z', 5.0, 10.0, 100_200.0), hourAt('2026-11-30T13:00:00Z', 3.0, 90.0)),
    ]);

    expect($blend->hours)->toHaveCount(2)
        ->and(min($blend->hours[0]->windDirection, 360.0 - $blend->hours[0]->windDirection))->toBeLessThan(1e-9)
        ->and($blend->hours[0]->seaLevelPressure)->toEqualWithDelta(100_100.0, 1e-9)
        ->and($blend->hours[0]->symbol)->toBe('rain')
        ->and($blend->spread[strtotime('2026-11-30T12:00:00Z')])->toMatchArray(['windDirection' => 20.0, 'seaLevelPressure' => 200.0])
        ->and($blend->providers[strtotime('2026-11-30T13:00:00Z')])->toBe(['b'])
        ->and($blend->hours[1]->windDirection)->toBe(90.0);
});

it('gives no direction when opposite winds cancel out', function (): void {
    $blend = ForecastBlend::of([
        sourceOf('a', hourAt('2026-11-30T12:00:00Z', 4.0, 90.0)),
        sourceOf('b', hourAt('2026-11-30T12:00:00Z', 4.0, 270.0)),
    ]);

    expect($blend->hours[0]->windDirection)->toBeNull()
        ->and($blend->spread[strtotime('2026-11-30T12:00:00Z')]['windDirection'])->toBe(180.0);
});

it('rejects values outside physical limits', function (): void {
    [$hour, $rejected] = WeatherQuality::check(new WeatherHour(new DateTimeImmutable('2026-11-30T12:00:00Z'), 400.0, 50_000.0, -1.0, 12.0, 370.0, 0.5, 1.2, 0.001, 0.0, null));

    expect($rejected)->toBe(['airTemperature', 'seaLevelPressure', 'windSpeed', 'windDirection', 'cloudCover'])
        ->and($hour->airTemperature)->toBeNull()
        ->and($hour->windGust)->toBe(12.0)
        ->and($hour->relativeHumidity)->toBe(0.5);
});
