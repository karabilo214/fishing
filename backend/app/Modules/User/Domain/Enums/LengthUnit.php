<?php

declare(strict_types=1);

namespace App\Modules\User\Domain\Enums;

/**
 * Lengths and depths (spec §30).
 */
enum LengthUnit: string
{
    case Meter = 'm';
    case Foot = 'ft';
}
