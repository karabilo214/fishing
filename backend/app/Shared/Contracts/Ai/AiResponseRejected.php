<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

use App\Shared\Exceptions\ApiException;

/** Expected final failure: the operation releases its reservation without publishing model output. */
final class AiResponseRejected extends ApiException
{
    public function __construct(public readonly AiRejectionReason $reason)
    {
        parent::__construct('ai_response_invalid', 502, 'AI response could not be verified');
    }
}
