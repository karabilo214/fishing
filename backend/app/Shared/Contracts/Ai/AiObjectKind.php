<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

enum AiObjectKind: string
{
    case Account = 'account';
    case Waterbody = 'waterbody';
    case Session = 'session';
    case Tackle = 'tackle';
    case Zone = 'zone';
    case Photo = 'photo';
}
