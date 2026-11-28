<?php

declare(strict_types=1);

namespace App\Modules\User\Domain\Enums;

/**
 * Where the user usually fishes from (spec §7).
 */
enum FishingFrom: string
{
    case Shore = 'shore';
    case Boat = 'boat';
    case Both = 'both';
}
