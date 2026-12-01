<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

/** Internal diagnostics only; never includes IDs, values, text or a validation error tree. */
enum AiRejectionReason: string
{
    case Structure = 'structure';
    case Binding = 'binding';
    case Facts = 'facts';
    case ObjectAccess = 'object_access';
    case Source = 'source';
    case Freshness = 'freshness';
    case Rules = 'rules';
    case UnapprovedContent = 'unapproved_content';
}
