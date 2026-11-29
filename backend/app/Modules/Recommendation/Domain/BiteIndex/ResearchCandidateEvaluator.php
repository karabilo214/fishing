<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

use InvalidArgumentException;

final readonly class ResearchCandidateEvaluator
{
    public function __construct(private ConditionMatcher $matcher = new ConditionMatcher()) {}

    /** @param array<string, bool|int|float|string|null> $facts */
    public function evaluate(ResearchCandidate $candidate, array $facts, float $gain, ?float $baseline = null): ResearchCandidateAssessment
    {
        if (! is_finite($gain) || $gain <= 0 || $gain > 100 || ($baseline !== null && (! is_finite($baseline) || $baseline < 0 || $baseline > 100))) {
            throw new InvalidArgumentException('Invalid explicit research assumptions.');
        }

        $conditions = $candidate->conditions;
        if ($candidate->signal->rangeCondition !== null) {
            $conditions[] = $candidate->signal->rangeCondition;
        }
        $matched = $this->matcher->match($conditions, $facts);
        $delta = null;
        $preview = null;

        if ($matched->status === ConditionStatus::Matched) {
            $fact = $candidate->signal->rangeCondition !== null ? $facts[$candidate->signal->rangeCondition->field] : null;
            if ($fact !== null && ! is_int($fact) && ! is_float($fact)) {
                throw new InvalidArgumentException('Numeric signal fact required.');
            }
            $delta = $candidate->signal->adjustment($gain, $fact);
            if ($baseline !== null) {
                $preview = new NumericInterval(max(0, min(100, $baseline + $delta->minimum)), max(0, min(100, $baseline + $delta->maximum)));
            }
        }

        return new ResearchCandidateAssessment($candidate->id, $matched, $delta, $preview, $gain, $baseline, $candidate->sources);
    }
}
