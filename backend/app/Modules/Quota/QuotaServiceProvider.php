<?php

declare(strict_types=1);

namespace App\Modules\Quota;

use App\Modules\Quota\Application\QuotaService;
use App\Modules\Quota\Infrastructure\Console\AllocateQuotaCommand;
use App\Modules\Quota\Infrastructure\Console\SetQuotaLimitCommand;
use App\Shared\Contracts\Quota\Quotas;
use App\Shared\Infrastructure\Modules\ModuleServiceProvider;

final class QuotaServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        $this->app->bind(Quotas::class, QuotaService::class);
    }

    public function boot(): void
    {
        parent::boot();
        if ($this->app->runningInConsole()) {
            $this->commands([AllocateQuotaCommand::class, SetQuotaLimitCommand::class]);
        }
    }
}
