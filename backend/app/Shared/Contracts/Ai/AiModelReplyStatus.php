<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

enum AiModelReplyStatus: string
{
    case Complete = 'complete';
    case Truncated = 'truncated';
    case Refused = 'refused';
}
