<?php

declare(strict_types=1);

use App\Modules\Waterbody\Domain\Relief\ReliefArtifact;

it('exports an empty versioned collection for missing or oversized source coverage', function (): void {
    $engine = new ReliefArtifact();
    $report = ['status' => 'insufficient_data', 'waterbody_id' => 'lake', 'dataset_id' => 'survey', 'transitions' => [], 'extrema' => []];
    $result = $engine->build($report);
    expect($result['feature_collection'])->toBe(['type' => 'FeatureCollection', 'features' => []])
        ->and($result['schema_version'])->toBe(ReliefArtifact::VERSION);
    expect($engine->build(array_reverse($report, true))['revision'])->toBe($result['revision']);
    expect($engine->build([...$report, 'status' => 'scope_too_large'])['revision'])->not->toBe($result['revision']);
});

it('never invents geometry when topology evidence or the required geometry is missing', function (): void {
    $report = ['waterbody_id' => 'lake', 'dataset_id' => 'survey', 'transitions' => [],
        'zones' => [['id' => 'source:a']], 'extrema' => [['zone' => 'source:a', 'kind' => 'local_rise_candidate', 'neighbors' => []]]];
    $engine = new ReliefArtifact();
    expect(fn() => $engine->build($report))->toThrow(UnexpectedValueException::class);
    expect(fn() => $engine->build($report, ['source:a' => ['type' => 'Point', 'coordinates' => [1, 2]]]))->toThrow(UnexpectedValueException::class);
    expect(fn() => $engine->build([...$report, 'zones' => []]))->toThrow(UnexpectedValueException::class);
});

it('exports class evidence as a candidate with zero lower bound rather than a verified pit', function (): void {
    $zone = ['id' => 'source:a', 'lake_ref' => 'L', 'survey_ref' => 'S', 'depth_min_m' => 1.5, 'depth_max_m' => 3.0];
    $report = ['waterbody_id' => 'lake', 'dataset_id' => 'survey', 'zones' => [$zone], 'transitions' => [], 'extrema' => [],
        'class_extrema' => [['zone' => 'source:a', 'kind' => 'local_deeper_class_candidate', 'neighbors' => ['source:b'], 'basis' => 'interval_class_order', 'minimum_relief_m' => 0.0]]];
    $geometry = ['type' => 'MultiPolygon', 'coordinates' => [[[[0, 0], [1, 0], [1, 1], [0, 0]]]]];
    $artifact = (new ReliefArtifact())->build($report, ['source:a' => $geometry]);
    $feature = $artifact['feature_collection']['features'][0];
    expect($artifact['schema_version'])->toBe('measured-relief-artifact/v2')
        ->and($feature['geometry'])->toBe($geometry)
        ->and($feature['properties']['kind'])->toBe('local_deeper_class_candidate')
        ->and($feature['properties']['minimum_relief_m'])->toBe(0.0);
});
