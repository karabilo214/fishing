<?php

declare(strict_types=1);

namespace App\Modules\User\Domain\Enums;

/**
 * Weights; g/kg and oz/lb are chosen by magnitude when displayed (spec §30).
 */
enum WeightUnit: string
{
    case Kilogram = 'kg';
    case Pound = 'lb';
}
