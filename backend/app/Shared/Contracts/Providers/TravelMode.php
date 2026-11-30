<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

enum TravelMode: string
{
    case Driving = 'driving';
    case Walking = 'walking';
    case Cycling = 'cycling';
}
