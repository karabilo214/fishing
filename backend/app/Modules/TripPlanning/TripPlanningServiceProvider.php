<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning;

use App\Modules\TripPlanning\Infrastructure\Routing\RegistryTripRoadRoutes;
use App\Shared\Contracts\Providers\ProviderCalls;
use App\Shared\Contracts\TripPlanning\TripRoadRoutes;
use App\Shared\Infrastructure\Modules\ModuleServiceProvider;
use App\Shared\Infrastructure\Routing\GoogleRoutes;
use Illuminate\Contracts\Foundation\Application;

final class TripPlanningServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        $this->app->bind(\App\Shared\Contracts\TripPlanning\TripPlaces::class, \App\Modules\TripPlanning\Application\GeoapifyTripPlaces::class);
        $this->app->singleton(Infrastructure\Geoapify\GeoapifyPlaces::class, static function (Application $app): Infrastructure\Geoapify\GeoapifyPlaces {
            $key = $app->make('config')->get('services.geoapify.api_key');
            return new Infrastructure\Geoapify\GeoapifyPlaces($app->make(\Illuminate\Http\Client\Factory::class), $app->make(Infrastructure\Geoapify\GeoapifyFreeBudget::class), is_string($key) ? $key : null);
        });
        $this->app->tag([\App\Modules\TripPlanning\Application\Sync\TripDraftSyncEntity::class], \App\Shared\Contracts\Sync\SyncEntity::TAG);
        $this->app->bind(TripRoadRoutes::class, static fn(Application $app): TripRoadRoutes => new RegistryTripRoadRoutes(
            [$app->make(GoogleRoutes::class)],
            $app->make(ProviderCalls::class),
            $app->make(\App\Shared\Contracts\Providers\ProviderCache::class),
        ));
    }
}
