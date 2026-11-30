<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

enum BiteIndexStatus: string
{
    case Computed = 'computed';
    /** Confirmed functions exist, but none applies to these facts. */
    case InsufficientData = 'insufficient_data';
    /** No confirmed function exists for the species. */
    case NoModel = 'no_model';
    /** No verified package is configured on this server. */
    case NoPackage = 'no_package';
}
