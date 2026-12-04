<?php

declare(strict_types=1);

use App\Modules\Waterbody\Domain\Relief\DepthInterval;
use App\Modules\Waterbody\Domain\Relief\ReliefTopology;

it('propagates interval uncertainty without midpoints slopes or a fabricated depth jump', function (): void {
    $change = (new DepthInterval(0, 5))->changeTo(new DepthInterval(5, 10));
    expect($change)->toBe(['min_m' => 0.0, 'max_m' => 10.0, 'direction' => 'undetermined']);
    expect((new DepthInterval(1, 2))->changeTo(new DepthInterval(5, 7)))->toBe(['min_m' => 3.0, 'max_m' => 6.0, 'direction' => 'deeper']);
    expect((new DepthInterval(5, 7))->changeTo(new DepthInterval(1, 2)))->toBe(['min_m' => -6.0, 'max_m' => -3.0, 'direction' => 'shallower']);
});

it('requires a covered boundary and strictly separated neighbors for an extremum candidate', function (): void {
    $zones = ['a' => ['depth' => new DepthInterval(8, 10), 'boundary_covered' => true],
        'b' => ['depth' => new DepthInterval(1, 3), 'boundary_covered' => false]];
    $engine = new ReliefTopology();
    $result = $engine->analyse($zones, [['a', 'b'], ['b', 'a'], ['a', 'b']]);
    expect($result['transitions'])->toHaveCount(1)->and($result['extrema'])->toBe([['zone' => 'a', 'kind' => 'local_depression_candidate', 'neighbors' => ['b']]]);
    $zones['a']['boundary_covered'] = false;
    expect($engine->analyse($zones, [['a', 'b']])['extrema'])->toBe([]);
    $zones['a'] = ['depth' => new DepthInterval(3, 10), 'boundary_covered' => true];
    expect($engine->analyse($zones, [['a', 'b']])['extrema'])->toBe([]);
    $zones['a'] = ['depth' => new DepthInterval(0, 0.5), 'boundary_covered' => true];
    expect($engine->analyse($zones, [['a', 'b']])['extrema'][0]['kind'])->toBe('local_rise_candidate');
    expect($engine->analyse($zones, [])['extrema'])->toBe([]);
});

it('is invariant to source delivery order and rejects dangling edges', function (): void {
    $a = ['depth' => new DepthInterval(1, 2), 'boundary_covered' => false];
    $b = ['depth' => new DepthInterval(5, 7), 'boundary_covered' => false];
    $engine = new ReliefTopology();
    expect($engine->analyse(['a' => $a, 'b' => $b], [['a', 'b']]))->toBe($engine->analyse(['b' => $b, 'a' => $a], [['b', 'a']]));
    expect(fn() => $engine->analyse(['a' => $a], [['a', 'missing']]))->toThrow(InvalidArgumentException::class);
});

it('rejects negative reversed nonfinite and overflowed depths', function (float $min, float $max): void {
    expect(fn() => new DepthInterval($min, $max))->toThrow(InvalidArgumentException::class);
})->with([[-1.0, 2.0], [3.0, 2.0], [0.0, INF], [NAN, 1.0]]);

it('keeps touching depth classes separate from a strictly proven depression', function (): void {
    $engine = new ReliefTopology();
    $zones = ['a' => ['depth' => new DepthInterval(1.5, 3), 'boundary_covered' => true],
        'b' => ['depth' => new DepthInterval(0, 1.5), 'boundary_covered' => false]];
    $result = $engine->analyse($zones, [['a', 'b']]);
    expect($result['transitions'][0]['direction'])->toBe('undetermined')->and($result['extrema'])->toBe([])
        ->and($result['class_extrema'])->toBe([['zone' => 'a', 'kind' => 'local_deeper_class_candidate',
            'neighbors' => ['b'], 'basis' => 'interval_class_order', 'minimum_relief_m' => 0.0]]);
    $zones['a']['boundary_covered'] = false;
    expect($engine->analyse($zones, [['a', 'b']])['class_extrema'])->toBe([]);
    $zones['a'] = ['depth' => new DepthInterval(1, 2), 'boundary_covered' => true];
    expect($engine->analyse($zones, [['a', 'b']])['class_extrema'])->toBe([]);
    $zones['a'] = ['depth' => new DepthInterval(0, 1.5), 'boundary_covered' => true];
    $zones['b']['depth'] = new DepthInterval(1.5, 3);
    expect($engine->analyse($zones, [['a', 'b']])['class_extrema'][0]['kind'])->toBe('local_shallower_class_candidate');
});

it('does not duplicate strict candidates or treat equal point intervals as distinct classes', function (): void {
    $engine = new ReliefTopology();
    $result = $engine->analyse(['a' => ['depth' => new DepthInterval(5, 6), 'boundary_covered' => true],
        'b' => ['depth' => new DepthInterval(0, 1), 'boundary_covered' => false]], [['a', 'b']]);
    expect($result['extrema'])->toHaveCount(1)->and($result['class_extrema'])->toBe([]);
    $point = ['depth' => new DepthInterval(1, 1), 'boundary_covered' => true];
    expect($engine->analyse(['a' => $point, 'b' => $point], [['a', 'b']])['class_extrema'])->toBe([]);
});

it('preserves the interval meaning of pinned real SYKE class topologies', function (): void {
    $control = json_decode(file_get_contents(dirname(__DIR__) . '/Fixtures/relief-syke-class-control-v1.json'), true, flags: JSON_THROW_ON_ERROR);
    expect($control['source']['dataset_id'])->toBe('syke-depth-areas')->and($control['cases'])->toHaveCount(3);
    foreach ($control['cases'] as $case) {
        $zones = [];
        foreach ($case['zones'] as $zone) {
            $zones[$zone['id']] = ['depth' => new DepthInterval($zone['depth_min_m'], $zone['depth_max_m']), 'boundary_covered' => $zone['boundary_covered']];
        }
        $result = (new ReliefTopology())->analyse($zones, $case['adjacencies']);
        expect($result['extrema'])->toBe([])->and($result['class_extrema'])->toHaveCount($case['expected_class_candidates']);
        foreach ($result['class_extrema'] as $candidate) {
            expect($candidate['minimum_relief_m'])->toBe(0.0);
        }
    }
});
