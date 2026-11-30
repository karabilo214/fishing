<?php

declare(strict_types=1);

namespace App\Modules\Waterbody;

use App\Modules\Waterbody\Infrastructure\Console\ImportBathymetryCommand;
use App\Modules\Waterbody\Infrastructure\Console\ImportWaterbodiesCommand;
use App\Shared\Infrastructure\Modules\ModuleServiceProvider;
use Illuminate\Cache\RateLimiting\Limit;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\RateLimiter;

final class WaterbodyServiceProvider extends ModuleServiceProvider
{
    public function boot(): void
    {
        parent::boot();

        RateLimiter::for('waterbodies', static fn(Request $request): Limit => Limit::perMinute(60)->by('waterbodies:' . $request->ip()));
        if ($this->app->runningInConsole()) {
            $this->commands([ImportWaterbodiesCommand::class, ImportBathymetryCommand::class]);
        }
    }
}
