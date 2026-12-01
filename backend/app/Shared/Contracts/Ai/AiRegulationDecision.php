<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

enum AiRegulationDecision: string
{
    case Allowed = 'allowed';
    case Prohibited = 'prohibited';
    case Unknown = 'unknown';
}
