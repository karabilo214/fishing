<?php

declare(strict_types=1);

namespace App\Modules\User\Domain\Enums;

/**
 * Wind and current speed (spec §30).
 */
enum SpeedUnit: string
{
    case MeterPerSecond = 'm_s';
    case KilometerPerHour = 'km_h';
    case MilePerHour = 'mph';
    case Knot = 'kn';
}
