<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

enum SignalMode: string
{
    case Linear = 'linear';
    case LogRatio = 'log_ratio';
    case DirectionOnly = 'direction_only';
}
