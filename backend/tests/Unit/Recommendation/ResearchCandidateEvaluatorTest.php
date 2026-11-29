<?php

declare(strict_types=1);

use App\Modules\Recommendation\Domain\BiteIndex\Condition;
use App\Modules\Recommendation\Domain\BiteIndex\EvidenceReference;
use App\Modules\Recommendation\Domain\BiteIndex\NumericInterval;
use App\Modules\Recommendation\Domain\BiteIndex\ResearchCandidate;
use App\Modules\Recommendation\Domain\BiteIndex\ResearchCandidateEvaluator;
use App\Modules\Recommendation\Domain\BiteIndex\ResearchSignal;

$cases = json_decode(file_get_contents(dirname(__DIR__, 2) . '/Fixtures/bite-research-signals.json'), true, 512, JSON_THROW_ON_ERROR);

it('matches the shared numerical research examples', function (array $case): void {
    $source = new EvidenceReference('study.json', str_repeat('a', 64));
    $signal = $case['signal'];
    if ($signal['mode'] === 'direction_only') {
        $model = ResearchSignal::directionOnly(true);
    } else {
        $bounds = new NumericInterval(...$signal['range']);
        $coefficients = new NumericInterval(...$signal['coefficient_sensitivity_range']);
        $model = $signal['mode'] === 'linear'
            ? ResearchSignal::linear($signal['field'], $bounds, $signal['reference'], $coefficients)
            : ResearchSignal::logRatio($signal['field'], $bounds, $signal['reference'], $coefficients);
    }
    $conditions = array_map(static fn(array $condition): Condition => Condition::equals($condition['field'], $condition['value']), $case['conditions']);
    $candidate = new ResearchCandidate('example', $conditions, $model, [$source]);
    $result = (new ResearchCandidateEvaluator())->evaluate($candidate, $case['facts'], $case['gain'], $case['baseline'])->toArray();

    foreach ($case['expected'] as $key => $expected) {
        if (in_array($key, ['delta_interval', 'preview_interval'], true) && $expected !== null) {
            expect($result[$key])->toEqualWithDelta($expected, 1e-10);
        } else {
            expect($result[$key])->toBe($expected);
        }
    }
    expect($result['index'])->toBeNull()
        ->and($result['eligible_for_index'])->toBeFalse()
        ->and($result['source_refs'][0]['report_sha256'])->toBe(str_repeat('a', 64));
})->with(array_map(static fn(array $case): array => [$case], $cases));

it('rejects invalid intervals and provenance', function (Closure $factory): void {
    $factory();
})->with([
    fn() => new NumericInterval(2, 1),
    fn() => new NumericInterval(NAN, 1),
    fn() => new EvidenceReference('../study.json', str_repeat('a', 64)),
    fn() => new EvidenceReference('study.json', 'unknown'),
    fn() => ResearchSignal::logRatio('density_per_m2', new NumericInterval(0, 2), 1, new NumericInterval(0.4, 0.6)),
    fn() => ResearchSignal::linear('clock', new NumericInterval(0, 2), 3, new NumericInterval(-1, 1)),
])->throws(InvalidArgumentException::class);

it('rejects missing evidence and empty scope conditions', function (bool $emptyConditions): void {
    new ResearchCandidate('example', $emptyConditions ? [] : [Condition::equals('country', 'FI')], ResearchSignal::directionOnly(true), $emptyConditions ? [new EvidenceReference('study.json', str_repeat('a', 64))] : []);
})->with([true, false])->throws(InvalidArgumentException::class);

it('rejects non-finite assumptions even when the rule is outside scope', function (): void {
    $candidate = new ResearchCandidate('example', [Condition::equals('country', 'FI')], ResearchSignal::directionOnly(true), [new EvidenceReference('study.json', str_repeat('a', 64))]);
    (new ResearchCandidateEvaluator())->evaluate($candidate, ['country' => 'DE'], NAN);
})->throws(InvalidArgumentException::class);

it('does not overflow a finite log ratio before limiting its influence', function (): void {
    $signal = ResearchSignal::logRatio('density', new NumericInterval(1e-308, 1e308), 1e-308, new NumericInterval(0.4, 0.6));
    expect($signal->adjustment(5, 1e308)->toArray())->toBe([5.0, 5.0]);
});

it('rejects arithmetic overflow instead of hiding it by clipping', function (): void {
    $signal = ResearchSignal::linear('value', new NumericInterval(-1e308, 1e308), -1e308, new NumericInterval(-1, 1));
    $signal->adjustment(5, 1e308);
})->throws(InvalidArgumentException::class);

it('supports a bounded negative qualitative effect without inventing a point estimate', function (): void {
    expect(ResearchSignal::directionOnly(false)->adjustment(5, null)->toArray())->toBe([-5.0, 0.0]);
});
