<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

enum DiscoveryShape: string
{
    case Linear = 'linear';
    case Log = 'log';
    /** Gaussian optimum exp(-(x - optimum)^2 / (2 sigma^2)): coefficient = -1 / (2 sigma^2). */
    case Gaussian = 'gaussian';

    public function formula(): string
    {
        return match ($this) {
            self::Linear => 'exp(coefficient * (x - reference))',
            self::Log => 'exp(coefficient * (ln(x) - reference))',
            self::Gaussian => 'exp(coefficient * (x - reference)^2)',
        };
    }
}
