<?php

declare(strict_types=1);

namespace App\Modules\Waterbody;

use App\Modules\Waterbody\Application\Ai\WaterbodyObjectVerifier;
use App\Modules\Waterbody\Application\Facts\WaterbodyRecommendationFacts;
use App\Modules\Waterbody\Application\Sync\FavoriteWaterbodySyncEntity;
use App\Modules\Waterbody\Application\WaterbodyImagesImporter;
use App\Modules\Waterbody\Application\WaterbodyInventory;
use App\Modules\Waterbody\Application\WaterbodyRoutes;
use App\Modules\Waterbody\Infrastructure\Console\ExportWaterbodyFramesCommand;
use App\Modules\Waterbody\Infrastructure\Console\ImportBathymetryCommand;
use App\Modules\Waterbody\Infrastructure\Console\ImportFishDistributionCommand;
use App\Modules\Waterbody\Infrastructure\Console\ImportNveBathymetryCommand;
use App\Modules\Waterbody\Infrastructure\Console\ImportRasterBathymetryCommand;
use App\Modules\Waterbody\Infrastructure\Console\ImportWaterbodiesCommand;
use App\Modules\Waterbody\Infrastructure\Console\ImportWaterbodyImagesCommand;
use App\Modules\Waterbody\Infrastructure\Console\ImportWaterbodyNamesCommand;
use App\Modules\Waterbody\Infrastructure\Console\MatchWaterbodyPointsCommand;
use App\Modules\Waterbody\Infrastructure\Google\GoogleRoutes;
use App\Shared\Contracts\Ai\AiObjectVerifier;
use App\Shared\Contracts\DataAdmin\DataInventory;
use App\Shared\Contracts\Providers\ProviderCache;
use App\Shared\Contracts\Providers\ProviderCalls;
use App\Shared\Contracts\Recommendation\RecommendationWaterbodies;
use App\Shared\Contracts\Sync\SyncEntity;
use App\Shared\Infrastructure\Modules\ModuleServiceProvider;
use Illuminate\Cache\RateLimiting\Limit;
use Illuminate\Contracts\Foundation\Application;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Http\Client\Factory as Http;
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
        $this->app->singleton(GoogleRoutes::class, static function (Application $app): GoogleRoutes {
            $key = $app->make('config')->get('services.google_maps.server_key');

            return new GoogleRoutes($app->make(Http::class), is_string($key) ? $key : null);
        });
        $this->app->singleton(WaterbodyRoutes::class, static fn(Application $app): WaterbodyRoutes => new WaterbodyRoutes(
            $app->make(ConnectionInterface::class),
            [$app->make(GoogleRoutes::class)],
            $app->make(ProviderCalls::class),
            $app->make(ProviderCache::class),
        ));
        $this->app->tag([FavoriteWaterbodySyncEntity::class], SyncEntity::TAG);
    }

    public function boot(): void
    {
        parent::boot();

        RateLimiter::for('waterbodies', static fn(Request $request): Limit => Limit::perMinute(60)->by('waterbodies:' . $request->ip()));
        RateLimiter::for('routes', static fn(Request $request): Limit => Limit::perMinute(10)->by('routes:' . $request->ip()));
        if ($this->app->runningInConsole()) {
            $this->commands([
                ImportFishDistributionCommand::class, ImportWaterbodiesCommand::class, ImportBathymetryCommand::class, ImportRasterBathymetryCommand::class, ImportNveBathymetryCommand::class, ImportWaterbodyNamesCommand::class,
                ImportWaterbodyImagesCommand::class, ExportWaterbodyFramesCommand::class, MatchWaterbodyPointsCommand::class,
            ]);
        }
    }
}
