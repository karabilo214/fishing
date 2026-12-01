<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

use App\Shared\Exceptions\ApiException;

/** Expected terminal operation failure; no internal queue retry or additional user charge. */
final class AiUnavailable extends ApiException
{
    public function __construct()
    {
        parent::__construct('ai_provider_unavailable', 503, 'AI service is unavailable');
    }
}
