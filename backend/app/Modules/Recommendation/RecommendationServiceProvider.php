<?php

declare(strict_types=1);

namespace App\Modules\Recommendation;

use App\Modules\Recommendation\Application\BiteIndexService;
use App\Modules\Recommendation\Application\DailyFactCollector;
use App\Modules\Recommendation\Application\DailyRecommendationHandler;
use App\Modules\Recommendation\Application\Ranking\WaterbodyRankingHandler;
use App\Modules\Recommendation\Infrastructure\Console\BiteIndexCommand;
use App\Modules\Recommendation\Infrastructure\Console\DailyFactsCommand;
use App\Modules\Recommendation\Infrastructure\Console\ResearchPreviewCommand;
use App\Shared\Contracts\Operations\OperationHandler;
use App\Shared\Contracts\Recommendation\DailyFactSource;
use App\Shared\Contracts\Recommendation\RecommendationWaterbodies;
use App\Shared\Infrastructure\Modules\ModuleServiceProvider;
use Illuminate\Contracts\Foundation\Application;
use LogicException;

final class RecommendationServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        parent::register();
        $this->app->bind(\App\Shared\Contracts\Recommendation\DailyFacts::class, DailyFactCollector::class);
        $this->app->bind(\App\Shared\Contracts\Recommendation\RecommendationFeedbackTargets::class, \App\Modules\Recommendation\Application\Feedback\FeedbackTargets::class);
        $this->app->tag([\App\Modules\Recommendation\Application\Feedback\FeedbackSyncEntity::class], \App\Shared\Contracts\Sync\SyncEntity::TAG);
        $this->app->tag([DailyRecommendationHandler::class, WaterbodyRankingHandler::class], OperationHandler::TAG);
        $this->app->singleton(BiteIndexService::class);
        $this->app->bind(DailyFactCollector::class, static function (Application $app): DailyFactCollector {
            $sources = [];
            foreach ($app->tagged(DailyFactSource::TAG) as $source) {
                if (! $source instanceof DailyFactSource) {
                    throw new LogicException('Invalid daily fact source.');
                }
                $sources[] = $source;
            }

            return new DailyFactCollector($app->make(RecommendationWaterbodies::class), $sources);
        });
    }

    public function boot(): void
    {
        parent::boot();

        if ($this->app->runningInConsole()) {
            $this->commands([ResearchPreviewCommand::class, BiteIndexCommand::class, DailyFactsCommand::class]);
        }
    }
}
