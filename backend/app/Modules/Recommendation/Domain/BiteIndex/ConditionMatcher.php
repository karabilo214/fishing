<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

use InvalidArgumentException;

final class ConditionMatcher
{
    /**
     * @param list<Condition> $conditions
     * @param array<string, bool|int|float|string|null> $facts
     */
    public function match(array $conditions, array $facts): ConditionResult
    {
        if ($conditions === []) {
            throw new InvalidArgumentException('Rule conditions cannot be empty.');
        }

        $missing = [];
        $mismatched = [];

        foreach ($conditions as $condition) {
            $fact = $facts[$condition->field] ?? null;

            if ($fact === null) {
                $missing[] = $condition->field;
            } elseif (! $condition->accepts($fact)) {
                $mismatched[] = $condition->field;
            }
        }

        $missing = array_values(array_unique($missing));
        $mismatched = array_values(array_unique($mismatched));
        sort($missing);
        sort($mismatched);

        $status = $mismatched !== [] ? ConditionStatus::OutsideScope
            : ($missing !== [] ? ConditionStatus::MissingFacts : ConditionStatus::Matched);

        return new ConditionResult($status, $missing, $mismatched);
    }
}
