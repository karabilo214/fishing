<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

use App\Shared\Exceptions\ApiException;

/** A provider refusal is terminal, not a reason to route around its restrictions. */
final class AiModelRefused extends ApiException
{
    public function __construct()
    {
        parent::__construct('ai_request_refused', 422, 'AI request could not be completed');
    }
}
