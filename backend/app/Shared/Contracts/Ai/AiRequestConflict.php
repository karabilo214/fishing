<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

use App\Shared\Exceptions\ApiException;

final class AiRequestConflict extends ApiException
{
    public function __construct()
    {
        parent::__construct('ai_request_conflict', 409, 'AI request conflicts with its recorded operation');
    }
}
