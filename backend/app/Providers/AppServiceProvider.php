<?php

declare(strict_types=1);

namespace App\Providers;

use Carbon\CarbonImmutable;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Facades\Date;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\ServiceProvider;

final class AppServiceProvider extends ServiceProvider
{
    public function boot(): void
    {
        // Dates are immutable value objects everywhere.
        Date::use(CarbonImmutable::class);

        // Outside production: fail on lazy loading, unknown attributes and silently discarded fills.
        Model::shouldBeStrict(! $this->app->isProduction());

        // Never allow migrate:fresh / db:wipe against production data.
        DB::prohibitDestructiveCommands($this->app->isProduction());
    }
}
