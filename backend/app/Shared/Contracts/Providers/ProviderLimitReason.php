<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

enum ProviderLimitReason: string
{
    case RateLimit = 'rate_limit';
    case Quota = 'quota';
    case BudgetBusy = 'budget_busy';
    case BudgetUnavailable = 'budget_unavailable';
}
