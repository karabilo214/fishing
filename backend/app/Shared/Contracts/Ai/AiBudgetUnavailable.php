<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

use App\Shared\Exceptions\ApiException;

final class AiBudgetUnavailable extends ApiException
{
    public function __construct()
    {
        parent::__construct('ai_budget_unavailable', 503, 'AI spending is currently restricted');
    }
}
