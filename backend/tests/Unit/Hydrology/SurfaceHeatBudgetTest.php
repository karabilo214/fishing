<?php

declare(strict_types=1);

use App\Modules\Hydrology\Domain\SurfaceHeatBudget;
use App\Modules\Hydrology\Domain\SurfaceTemperatureModel;
use App\Modules\Hydrology\Domain\SurfaceTemperatureProfile;
use App\Modules\Hydrology\Domain\ThermalForcing;

function thermalFixture(): array
{
    return json_decode(file_get_contents(__DIR__ . '/../../Fixtures/water-temperature-model.json'), true, 512, JSON_THROW_ON_ERROR);
}

function thermalProfile(): SurfaceTemperatureProfile
{
    return SurfaceTemperatureProfile::fromJson(file_get_contents(__DIR__ . '/../../../resources/data/water_temperature.json'));
}

function thermalForcing(array $row): ThermalForcing
{
    return new ThermalForcing($row['air_temperature_k'], $row['relative_humidity'], $row['wind_10m_m_s'], $row['surface_pressure_pa'], $row['shortwave_down_w_m2'], $row['longwave_down_w_m2']);
}

it('matches Python heat budget, cooling and freezing fixtures', function (): void {
    $profile = thermalProfile();
    $budget = new SurfaceHeatBudget($profile->depthM, $profile->exchangeCoefficient);
    foreach (thermalFixture()['step_cases'] as $case) {
        $actual = $budget->advance($case['initial_k'], thermalForcing($case['forcing']));
        if ($case['expected_k'] === null) {
            expect($actual)->toBeNull();
        } else {
            expect($actual)->toEqualWithDelta($case['expected_k'], 1e-9);
        }
    }
});

it('matches the complete rolling Python forecast and pins its learned profile', function (): void {
    $fixture = thermalFixture();
    $profile = thermalProfile();
    expect(hash_file('sha256', __DIR__ . '/../../../resources/data/water_temperature.json'))->toBe($fixture['profile_sha256']);
    $weather = array_map(thermalForcing(...), $fixture['rolling']['weather']);
    $model = new SurfaceTemperatureModel(new SurfaceHeatBudget($profile->depthM, $profile->exchangeCoefficient), $profile->biasCorrectionK, $profile->energyWeight, $profile->airMemoryDays);
    $target = new DateTimeImmutable($fixture['rolling']['target']);
    expect($model->predict($weather, $target)->temperatureK)->toEqualWithDelta($fixture['rolling']['expected_k'], 1e-9);
    // An unavailable day cannot be filled with zero or an unrelated observation.
    unset($weather['2025-06-10']);
    expect($model->predict($weather, $target)->temperatureK)->toBeNull()
        ->and($model->predict($weather, $target)->reason)->toBe('missing_forcing');
});

it('rejects invalid forcing and unsupported model profiles', function (): void {
    expect(fn() => new ThermalForcing(NAN, 0.5, 3, 101325, 200, 330))->toThrow(InvalidArgumentException::class)
        ->and(fn() => new SurfaceHeatBudget(0, 0.0013))->toThrow(InvalidArgumentException::class)
        ->and(fn() => SurfaceTemperatureProfile::fromJson('{"experimental":false}'))->toThrow(UnexpectedValueException::class);
});


it('does not infer possible freezing from an incomplete forcing history', function (): void {
    $profile = thermalProfile();
    $target = new DateTimeImmutable('2026-12-04');
    $model = new SurfaceTemperatureModel(new SurfaceHeatBudget($profile->depthM, $profile->exchangeCoefficient), $profile->biasCorrectionK);
    $weather = [];
    for ($i = 8; $i <= 30; $i++) {
        $weather[$target->modify('-' . $i . ' days')->format('Y-m-d')] = new ThermalForcing(248.15, 0.7, 3, 101325, 0, 200);
    }
    expect($model->predict($weather, $target)->freezingPossible)->toBeTrue();
    unset($weather[$target->modify('-8 days')->format('Y-m-d')]);
    $prediction = $model->predict($weather, $target);
    expect($prediction->reason)->toBe('missing_forcing')->and($prediction->freezingPossible)->toBeFalse();
});
