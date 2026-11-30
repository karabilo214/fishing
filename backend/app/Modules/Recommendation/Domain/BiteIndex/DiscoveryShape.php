<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

enum DiscoveryShape: string
{
    case Linear = 'linear';
    case Log = 'log';

    public function formula(): string
    {
        return match ($this) {
            self::Linear => 'exp(coefficient * (x - reference))',
            self::Log => 'exp(coefficient * (ln(x) - reference))',
        };
    }
}
