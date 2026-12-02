<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning;

use App\Modules\TripPlanning\Infrastructure\Routing\RegistryTripRoadRoutes;
use App\Shared\Contracts\Providers\ProviderCalls;
use App\Shared\Contracts\TripPlanning\TripRoadRoutes;
use App\Shared\Infrastructure\Modules\ModuleServiceProvider;
use Illuminate\Contracts\Foundation\Application;

final class TripPlanningServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        $this->app->bind(\App\Shared\Contracts\TripPlanning\TripPlaces::class, static function (Application $app): \App\Shared\Contracts\TripPlanning\TripPlaces {
            return match ($app->make('config')->get('services.geoapify.mode', 'authority')) {
                'authority' => $app->make(\App\Modules\TripPlanning\Application\GeoapifyTripPlaces::class),
                'proxy' => new Infrastructure\Proxy\ProxyTripPlaces($app->make(Infrastructure\Proxy\GeoAuthority::class)),
                default => throw Infrastructure\Proxy\GeoAuthority::unavailable(),
            };
        });
        $this->app->singleton(Infrastructure\Proxy\GeoAuthority::class, static function (Application $app): Infrastructure\Proxy\GeoAuthority {
            $base = $app->make('config')->get('services.geoapify.proxy_base_url');
            $own = $app->make('config')->get('app.url');
            return new Infrastructure\Proxy\GeoAuthority($app->make(\Illuminate\Http\Client\Factory::class), is_string($base) ? $base : null, is_string($own) ? $own : null);
        });
        $this->app->singleton(Infrastructure\Geoapify\GeoapifyRoutes::class, static function (Application $app): Infrastructure\Geoapify\GeoapifyRoutes {
            $key = $app->make('config')->get('services.geoapify.api_key');
            return new Infrastructure\Geoapify\GeoapifyRoutes($app->make(\Illuminate\Http\Client\Factory::class), $app->make(Infrastructure\Geoapify\GeoapifyFreeBudget::class), is_string($key) ? $key : null);
        });
        $this->app->singleton(Infrastructure\Geoapify\GeoapifyPlaces::class, static function (Application $app): Infrastructure\Geoapify\GeoapifyPlaces {
            $key = $app->make('config')->get('services.geoapify.api_key');
            return new Infrastructure\Geoapify\GeoapifyPlaces($app->make(\Illuminate\Http\Client\Factory::class), $app->make(Infrastructure\Geoapify\GeoapifyFreeBudget::class), is_string($key) ? $key : null);
        });
        $this->app->tag([\App\Modules\TripPlanning\Application\Sync\TripDraftSyncEntity::class], \App\Shared\Contracts\Sync\SyncEntity::TAG);
        $this->app->bind(TripRoadRoutes::class, static function (Application $app): TripRoadRoutes {
            return match ($app->make('config')->get('services.geoapify.mode', 'authority')) {
                'authority' => new RegistryTripRoadRoutes([$app->make(Infrastructure\Geoapify\GeoapifyRoutes::class)], $app->make(ProviderCalls::class), $app->make(\App\Shared\Contracts\Providers\ProviderCache::class)),
                'proxy' => new Infrastructure\Proxy\ProxyTripRoadRoutes($app->make(Infrastructure\Proxy\GeoAuthority::class)),
                default => throw Infrastructure\Proxy\GeoAuthority::unavailable(),
            };
        });
    }
}
