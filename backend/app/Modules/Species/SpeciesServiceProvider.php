<?php

declare(strict_types=1);

namespace App\Modules\Species;

use App\Shared\Infrastructure\Modules\ModuleServiceProvider;
use Illuminate\Cache\RateLimiting\Limit;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\RateLimiter;

final class SpeciesServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        $this->app->tag([Application\Recognition\RecognitionHandler::class], \App\Shared\Contracts\Operations\OperationHandler::TAG);
        $this->app->bind(\App\Shared\Contracts\Species\SpeciesCatalogue::class, Application\CatalogueReader::class);
    }
    public function boot(): void
    {
        parent::boot();
        RateLimiter::for('species-catalog', static fn(Request $request): Limit => Limit::perMinute(300)->by('species-catalog:' . $request->ip()));
        if ($this->app->runningInConsole()) {
            $this->commands([Infrastructure\Console\ImportSpeciesCommand::class, Infrastructure\Console\EnableSpeciesCommand::class]);
        }
    }
}
