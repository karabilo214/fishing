<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

use App\Shared\Exceptions\ApiException;

final class AiDisclosureUnavailable extends ApiException
{
    public function __construct()
    {
        parent::__construct('ai_disclosure_unavailable', 503, 'AI data disclosure is not supported');
    }
}
