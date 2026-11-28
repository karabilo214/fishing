<?php

declare(strict_types=1);

namespace App\Modules\User\Domain\Enums;

/**
 * Temperatures (spec §30).
 */
enum TemperatureUnit: string
{
    case Celsius = 'c';
    case Fahrenheit = 'f';
}
