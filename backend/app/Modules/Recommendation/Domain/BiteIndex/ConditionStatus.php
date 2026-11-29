<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

enum ConditionStatus: string
{
    case Matched = 'matched';
    case MissingFacts = 'missing_facts';
    case OutsideScope = 'out_of_scope';
}
