<?php

declare(strict_types=1);

namespace App\Modules\Waterbody;

use App\Modules\Waterbody\Application\Ai\WaterbodyObjectVerifier;
use App\Modules\Waterbody\Application\DepthGridRequests;
use App\Modules\Waterbody\Application\DepthTileRequests;
use App\Modules\Waterbody\Application\DepthWorkload;
use App\Modules\Waterbody\Application\Facts\WaterbodyRecommendationFacts;
use App\Modules\Waterbody\Application\Sync\FavoriteWaterbodySyncEntity;
use App\Modules\Waterbody\Application\WaterbodyImagesImporter;
use App\Modules\Waterbody\Application\WaterbodyInventory;
use App\Modules\Waterbody\Application\WaterbodyRoutes;
use App\Modules\Waterbody\Infrastructure\Console\ExportWaterbodyFramesCommand;
use App\Modules\Waterbody\Infrastructure\Console\ExportWaterbodyGeometriesCommand;
use App\Modules\Waterbody\Infrastructure\Console\ImportBathymetryCommand;
use App\Modules\Waterbody\Infrastructure\Console\ImportDepthGridCommand;
use App\Modules\Waterbody\Infrastructure\Console\ImportFishDistributionCommand;
use App\Modules\Waterbody\Infrastructure\Console\ImportNveBathymetryCommand;
use App\Modules\Waterbody\Infrastructure\Console\ImportRasterBathymetryCommand;
use App\Modules\Waterbody\Infrastructure\Console\ImportWaterbodiesCommand;
use App\Modules\Waterbody\Infrastructure\Console\ImportWaterbodyImagesCommand;
use App\Modules\Waterbody\Infrastructure\Console\ImportWaterbodyNamesCommand;
use App\Modules\Waterbody\Infrastructure\Console\MatchWaterbodyPointsCommand;
use App\Shared\Contracts\Ai\AiObjectVerifier;
use App\Shared\Contracts\DataAdmin\DataInventory;
use App\Shared\Contracts\Providers\ProviderCache;
use App\Shared\Contracts\Providers\ProviderCalls;
use App\Shared\Contracts\Recommendation\RecommendationWaterbodies;
use App\Shared\Contracts\Sync\SyncEntity;
use App\Shared\Contracts\Workloads\WorkloadMetrics;
use App\Shared\Infrastructure\Modules\ModuleServiceProvider;
use App\Shared\Infrastructure\Routing\GoogleRoutes;
use Illuminate\Cache\RateLimiting\Limit;
use Illuminate\Console\Scheduling\Schedule;
use Illuminate\Contracts\Foundation\Application;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\RateLimiter;

final class WaterbodyServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        $this->app->tag([WaterbodyObjectVerifier::class], AiObjectVerifier::TAG);
        $this->app->singleton(RecommendationWaterbodies::class, WaterbodyRecommendationFacts::class);
        $this->app->tag([WaterbodyInventory::class], DataInventory::TAG);
        $this->app->singleton(WaterbodyImagesImporter::class, static fn(Application $app): WaterbodyImagesImporter => new WaterbodyImagesImporter(
            $app->make('db')->connection(),
            $app->make('filesystem')->disk('media-public'),
        ));
        $this->app->singleton(WaterbodyRoutes::class, static fn(Application $app): WaterbodyRoutes => new WaterbodyRoutes(
            $app->make(ConnectionInterface::class),
            [$app->make(GoogleRoutes::class)],
            $app->make(ProviderCalls::class),
            $app->make(ProviderCache::class),
        ));
        $this->app->tag([FavoriteWaterbodySyncEntity::class], SyncEntity::TAG);
        $this->app->tag([DepthWorkload::class], WorkloadMetrics::TAG);
    }

    public function boot(): void
    {
        parent::boot();

        RateLimiter::for('waterbodies', static fn(Request $request): Limit => Limit::perMinute(60)->by('waterbodies:' . $request->ip()));
        RateLimiter::for('routes', static fn(Request $request): Limit => Limit::perMinute(10)->by('routes:' . $request->ip()));
        // Each new waterbody starts a satellite computation on the server: a tight limit.
        RateLimiter::for('depth-grid-requests', static fn(Request $request): Limit => Limit::perMinute(10)->by('depth-grid:' . $request->ip()));
        $this->callAfterResolving(Schedule::class, static function (Schedule $schedule): void {
            $schedule->call(static fn() => app(DepthGridRequests::class)->importComputed())
                ->name('depth-grids-import-computed')->everyMinute()->withoutOverlapping()->onOneServer();
            $schedule->call(static fn() => app(DepthTileRequests::class)->importComputed())
                ->name('depth-tiles-import-computed')->everyMinute()->withoutOverlapping()->onOneServer();
            $schedule->call(static fn() => app(DepthWorkload::class)->prune())
                ->name('depth-workload-prune')->daily()->onOneServer();
        });
        if ($this->app->runningInConsole()) {
            $this->commands([
                ImportFishDistributionCommand::class, ImportWaterbodiesCommand::class, ImportBathymetryCommand::class, ImportRasterBathymetryCommand::class, ImportNveBathymetryCommand::class, ImportWaterbodyNamesCommand::class,
                ImportWaterbodyImagesCommand::class, ExportWaterbodyFramesCommand::class, MatchWaterbodyPointsCommand::class,
                ImportDepthGridCommand::class, ExportWaterbodyGeometriesCommand::class, Infrastructure\Console\AnalyseMeasuredReliefCommand::class, Infrastructure\Console\ReliefSnapshotCommand::class, Infrastructure\Console\BuildReliefBatchCommand::class,
            ]);
        }
    }
}
