<?php

declare(strict_types=1);

namespace App\Modules\User\Domain\Enums;

/**
 * Distances (spec §30).
 */
enum DistanceUnit: string
{
    case Kilometer = 'km';
    case Mile = 'mi';
}
