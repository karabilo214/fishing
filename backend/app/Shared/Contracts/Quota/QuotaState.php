<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Quota;

enum QuotaState: string
{
    case Created = 'CREATED';
    case Reserved = 'QUOTA_RESERVED';
    case Processing = 'PROCESSING';
    case Validated = 'VALIDATED';
    case Committed = 'COMMITTED';
    case Released = 'RELEASED';
}
