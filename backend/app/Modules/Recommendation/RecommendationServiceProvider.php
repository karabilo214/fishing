<?php

declare(strict_types=1);

namespace App\Modules\Recommendation;

use App\Modules\Recommendation\Application\BiteIndexService;
use App\Modules\Recommendation\Infrastructure\Console\BiteIndexCommand;
use App\Modules\Recommendation\Infrastructure\Console\ResearchPreviewCommand;
use App\Shared\Infrastructure\Modules\ModuleServiceProvider;

final class RecommendationServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        parent::register();
        $this->app->singleton(BiteIndexService::class);
    }

    public function boot(): void
    {
        parent::boot();

        if ($this->app->runningInConsole()) {
            $this->commands([ResearchPreviewCommand::class, BiteIndexCommand::class]);
        }
    }
}
