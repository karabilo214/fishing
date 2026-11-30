<?php

declare(strict_types=1);

use App\Modules\Recommendation\Domain\BiteIndex\BiteIndexCalculator;
use App\Modules\Recommendation\Infrastructure\BiteIndex\DiscoveryPackageLoader;

/** @return array{functions: list<array<string, mixed>>, cases: list<array{name: string, scientific_name: string, facts: array<string, mixed>, expected: array<string, mixed>}>} */
function biteIndexFixture(): array
{
    /** @var array{functions: list<array<string, mixed>>, cases: list<array{name: string, scientific_name: string, facts: array<string, mixed>, expected: array<string, mixed>}>} */
    return json_decode((string) file_get_contents(__DIR__ . '/../../Fixtures/bite-index-assessments.json'), true, 64, JSON_THROW_ON_ERROR);
}

it('matches the Python reference activity index for every shared scenario', function (): void {
    $fixture = biteIndexFixture();
    $json = json_encode([
        'format' => 'fishtactix.discovery-package/v1',
        'package_version' => '9.9.9',
        'source_run' => ['run_id' => 'synthetic', 'result_sha256' => str_repeat('c', 64), 'policy_version' => '1.1.0'],
        'index_mapping' => null,
        'functions' => $fixture['functions'],
        'experimental' => [],
    ], JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION);
    $package = (new DiscoveryPackageLoader())->load($json, hash('sha256', $json));

    foreach ($fixture['cases'] as $case) {
        $actual = (new BiteIndexCalculator())->assess($package, $case['scientific_name'], $case['facts'])->toArray();
        $expected = $case['expected'];
        expect($actual['status'])->toBe($expected['status'], $case['name'])
            ->and($actual['meaning'])->toBe('activity_relative_to_typical_conditions');
        foreach (['index', 'rate_ratio', 'completeness'] as $field) {
            if ($expected[$field] === null) {
                expect($actual[$field])->toBeNull();
            } else {
                expect($actual[$field])->toEqualWithDelta($expected[$field], 1e-10, $case['name'] . ' ' . $field);
            }
        }
        if ($expected['index_interval'] !== null) {
            /** @var array{float, float} $interval */
            $interval = $expected['index_interval'];
            expect($actual['index_interval'][0] ?? null)->toEqualWithDelta($interval[0], 1e-10)
                ->and($actual['index_interval'][1] ?? null)->toEqualWithDelta($interval[1], 1e-10);
        }
        if ($actual['index'] !== null) {
            expect($actual['index'])->toBeGreaterThanOrEqual(10.0)->toBeLessThanOrEqual(85.0);
        }
        /** @var list<array<string, mixed>> $contributions */
        $contributions = $expected['contributions'];
        expect(array_column($actual['contributions'], 'function_id'))->toBe(array_column($contributions, 'function_id'))
            ->and(array_column($actual['contributions'], 'status'))->toBe(array_column($contributions, 'status'));
    }
});
