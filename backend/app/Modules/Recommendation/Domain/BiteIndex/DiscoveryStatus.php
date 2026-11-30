<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

enum DiscoveryStatus: string
{
    case Applicable = 'applicable';
    case MissingFacts = 'missing_facts';
    case OutOfDomain = 'out_of_domain';
}
