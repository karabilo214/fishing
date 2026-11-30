<?php

declare(strict_types=1);

use App\Modules\Recommendation\Domain\BiteIndex\ActivityIndexScale;
use App\Modules\Recommendation\Domain\BiteIndex\NumericInterval;

/** @return list<array{name: string, ratio: float|int, index: float|int|null}> */
function activityScaleCases(): array
{
    /** @var list<array{name: string, ratio: float|int, index: float|int|null}> */
    return json_decode((string) file_get_contents(__DIR__ . '/../../Fixtures/activity-index-scale.json'), true, 8, JSON_THROW_ON_ERROR);
}

it('maps rate ratios to the shared activity index examples', function (): void {
    foreach (activityScaleCases() as $case) {
        if ($case['index'] === null) {
            expect(fn() => ActivityIndexScale::fromRateRatio((float) $case['ratio']))->toThrow(InvalidArgumentException::class);

            continue;
        }
        expect(ActivityIndexScale::fromRateRatio((float) $case['ratio']))->toEqualWithDelta((float) $case['index'], 1e-10, $case['name']);
    }
});

it('keeps typical conditions at 50 and never leaves the display range', function (): void {
    expect(ActivityIndexScale::fromRateRatio(1.0))->toBe(ActivityIndexScale::TYPICAL);
    foreach ([1e-12, 1e-3, 0.3, 1.0, 3.0, 1e3, 1e12] as $ratio) {
        $index = ActivityIndexScale::fromRateRatio($ratio);
        expect($index)->toBeGreaterThanOrEqual(10.0)->toBeLessThanOrEqual(85.0);
    }
});

it('maps an uncertainty interval monotonically', function (): void {
    $interval = ActivityIndexScale::intervalFromRateRatios(new NumericInterval(0.5, 2.0));

    expect($interval->minimum)->toEqualWithDelta(33.333333333333336, 1e-10)
        ->and($interval->maximum)->toEqualWithDelta(66.66666666666667, 1e-10);
});

it('rejects a non-finite ratio', function (): void {
    ActivityIndexScale::fromRateRatio(INF);
})->throws(InvalidArgumentException::class);
