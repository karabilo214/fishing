<?php

declare(strict_types=1);

namespace App\Modules\Weather;

use App\Modules\Weather\Application\WeatherSamples;
use App\Modules\Weather\Application\WeatherService;
use App\Modules\Weather\Infrastructure\Fmi\FmiOpenDataForecast;
use App\Modules\Weather\Infrastructure\MetNorway\MetNorwayLocationforecast;
use App\Shared\Contracts\Providers\ProviderCalls;
use App\Shared\Infrastructure\Modules\ModuleServiceProvider;
use Illuminate\Cache\RateLimiting\Limit;
use Illuminate\Contracts\Cache\Repository as Cache;
use Illuminate\Contracts\Foundation\Application;
use Illuminate\Http\Client\Factory as Http;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\RateLimiter;

final class WeatherServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        $this->app->singleton(MetNorwayLocationforecast::class, static function (Application $app): MetNorwayLocationforecast {
            $agent = $app->make('config')->get('services.met_norway.user_agent');

            return new MetNorwayLocationforecast($app->make(Http::class), $app->make(Cache::class), is_string($agent) ? $agent : null);
        });
        $this->app->singleton(FmiOpenDataForecast::class, static fn(Application $app): FmiOpenDataForecast => new FmiOpenDataForecast(
            $app->make(Http::class),
            $app->make(Cache::class),
            (bool) $app->make('config')->get('services.fmi_open_data.enabled', true),
        ));
        $this->app->singleton(WeatherService::class, static fn(Application $app): WeatherService => new WeatherService(
            [$app->make(MetNorwayLocationforecast::class), $app->make(FmiOpenDataForecast::class)],
            $app->make(ProviderCalls::class),
            $app->make(Cache::class),
            $app->make(WeatherSamples::class),
        ));
    }

    public function boot(): void
    {
        parent::boot();

        RateLimiter::for('weather', static fn(Request $request): Limit => Limit::perMinute(60)->by('weather:' . $request->ip()));
    }
}
