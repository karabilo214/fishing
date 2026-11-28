<?php

declare(strict_types=1);

namespace App\Modules\User\Domain\Enums;

/**
 * Preferred fishing methods (spec §7). Interim list approved on 28.11.2026; may be extended.
 */
enum FishingMethod: string
{
    case Spinning = 'spinning';
    case Float = 'float';
    case Feeder = 'feeder';
    case Fly = 'fly';
    case Carp = 'carp';
    case Trolling = 'trolling';
    case Ice = 'ice';
    case Sea = 'sea';
}
