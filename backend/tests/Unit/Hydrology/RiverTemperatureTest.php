<?php

declare(strict_types=1);

use App\Modules\Hydrology\Domain\RiverTemperatureModel;
use App\Modules\Hydrology\Domain\RiverTemperatureProfile;

it('matches the independent Python river fixtures including all weather features', function (): void {
    $path = __DIR__ . '/../../../resources/data/river_water_temperature.json';
    $profile = RiverTemperatureProfile::fromJson(file_get_contents($path));
    $fixture = json_decode(file_get_contents(__DIR__ . '/../../Fixtures/river-temperature-model.json'), true, flags: JSON_THROW_ON_ERROR);
    expect(hash_file('sha256', $path))->toBe($fixture['profile_sha256']);
    $model = new RiverTemperatureModel();
    foreach ($fixture['cases'] as $case) {
        $target = new DateTimeImmutable($case['target']);
        $actual = $model->features($case['weather'], $target, $case['latitude']);
        foreach ($case['features'] as $i => $value) {
            expect($actual[$i])->toEqualWithDelta($value, 1e-9);
        }
        expect($model->predict($case['weather'], $target, $case['latitude'], $profile)->temperatureK)->toEqualWithDelta($case['expected_k'], 1e-9);
        unset($case['weather'][$target->modify('-10 days')->format('Y-m-d')]);
        expect($model->predict($case['weather'], $target, $case['latitude'], $profile)->reason)->toBe('missing_forcing');
    }
});

it('rejects nonfinite or incompatible river profiles', function (): void {
    $data = json_decode(file_get_contents(__DIR__ . '/../../../resources/data/river_water_temperature.json'), true, flags: JSON_THROW_ON_ERROR);
    $data['parameters']['scale'][0] = 0;
    expect(fn() => RiverTemperatureProfile::fromJson(json_encode($data, JSON_THROW_ON_ERROR)))->toThrow(InvalidArgumentException::class);
});

it('does not clip winter or overheated river predictions into invented observations', function (): void {
    $profile = RiverTemperatureProfile::fromJson(file_get_contents(__DIR__ . '/../../../resources/data/river_water_temperature.json'));
    $model = new RiverTemperatureModel();
    $target = new DateTimeImmutable('2025-07-01');
    foreach ([253.15, 323.15] as $air) {
        $weather = [];
        for ($day = 4; $day <= 30; $day++) {
            $weather[$target->modify('-' . $day . ' days')->format('Y-m-d')] = [$air, $air - 2, $air + 2, 0.7, 3.0, 101325.0];
        }
        $prediction = $model->predict($weather, $target, 61, $profile);
        expect($prediction->temperatureK)->toBeNull()->and($prediction->reason)->toBe('outside_open_water_domain')
            ->and($prediction->freezingPossible)->toBe($air < 273.15);
    }
});
