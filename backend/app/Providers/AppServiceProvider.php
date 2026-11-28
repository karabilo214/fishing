<?php

declare(strict_types=1);

namespace App\Providers;

use Carbon\CarbonImmutable;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Http\Middleware\TrustProxies;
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

        // Behind Caddy and nginx: client IP (rate limits, audit) and scheme come from X-Forwarded-*.
        /** @var list<string> $proxies */
        $proxies = config('api.trusted_proxies', []);
        TrustProxies::at($proxies);

        // Never allow migrate:fresh / db:wipe against production data.
        DB::prohibitDestructiveCommands($this->app->isProduction());
    }
}
