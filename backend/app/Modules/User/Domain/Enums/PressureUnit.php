<?php

declare(strict_types=1);

namespace App\Modules\User\Domain\Enums;

/**
 * Atmospheric pressure (spec §30).
 */
enum PressureUnit: string
{
    case Hectopascal = 'hpa';
    case MillimeterOfMercury = 'mmhg';
    case InchOfMercury = 'inhg';
}
