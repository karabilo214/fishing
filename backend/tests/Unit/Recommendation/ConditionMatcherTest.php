<?php

declare(strict_types=1);

use App\Modules\Recommendation\Domain\BiteIndex\Condition;
use App\Modules\Recommendation\Domain\BiteIndex\ConditionMatcher;

$cases = json_decode(file_get_contents(dirname(__DIR__, 2) . '/Fixtures/bite-conditions.json'), true, 512, JSON_THROW_ON_ERROR);

it('matches the shared research contract', function (array $case): void {
    $conditions = array_map(static fn(array $item): Condition => match ($item['operator']) {
        'eq' => Condition::equals($item['field'], $item['value']),
        'in' => Condition::oneOf($item['field'], $item['value']),
        'between' => Condition::between($item['field'], $item['value'][0], $item['value'][1]),
    }, $case['conditions']);

    expect((new ConditionMatcher())->match($conditions, $case['facts'])->toArray())->toBe($case['expected']);
})->with(array_map(static fn(array $case): array => [$case], $cases));

it('rejects an empty universal rule', function (): void {
    (new ConditionMatcher())->match([], []);
})->throws(InvalidArgumentException::class);

it('rejects invalid condition definitions', function (Closure $condition): void {
    $condition();
})->with([
    fn() => Condition::oneOf('country', []),
    fn() => Condition::oneOf('country', [null]),
    fn() => Condition::oneOf('country', [['FI']]),
    fn() => Condition::between('depth_m', 2, 1),
    fn() => Condition::equals('invalid field', 'value'),
    fn() => Condition::equals('density_per_m2', NAN),
])->throws(InvalidArgumentException::class);

it('rejects non-finite and non-numeric range facts', function (mixed $fact): void {
    (new ConditionMatcher())->match([Condition::between('depth_m', 0, 2)], ['depth_m' => $fact]);
})->with([NAN, INF, true, '1.5'])->throws(InvalidArgumentException::class);
