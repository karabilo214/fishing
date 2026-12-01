<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

use App\Shared\Exceptions\ApiException;

/** A previous invocation may have been billed. Never resolve this by sending another call. */
final class AiRequestIndeterminate extends ApiException
{
    public function __construct()
    {
        parent::__construct('ai_request_indeterminate', 503, 'AI request outcome is not confirmed');
    }
}
