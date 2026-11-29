<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

enum ConditionOperator: string
{
    case Equals = 'eq';
    case OneOf = 'in';
    case Between = 'between';
}
