<?php

declare(strict_types=1);

namespace App\Modules\Weather;

use App\Modules\Weather\Application\Facts\WeatherRecommendationFacts;
use App\Modules\Weather\Application\WeatherAlerts;
use App\Modules\Weather\Application\WeatherInventory;
use App\Modules\Weather\Application\WeatherSamples;
use App\Modules\Weather\Application\WeatherService;
use App\Modules\Weather\Infrastructure\ConditionalFeed;
use App\Modules\Weather\Infrastructure\Console\RefreshWeatherAlertsCommand;
use App\Modules\Weather\Infrastructure\Fmi\FmiCapWarnings;
use App\Modules\Weather\Infrastructure\Fmi\FmiOpenDataForecast;
use App\Modules\Weather\Infrastructure\MetNorway\MetNorwayAlerts;
use App\Modules\Weather\Infrastructure\MetNorway\MetNorwayLocationforecast;
use App\Shared\Contracts\DataAdmin\DataInventory;
use App\Shared\Contracts\Providers\ProviderCalls;
use App\Shared\Contracts\Recommendation\DailyFactSource;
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
        $this->app->bind(\App\Shared\Contracts\Weather\WeatherForecastWindows::class, \App\Modules\Weather\Application\WeatherForecastWindow::class);
        $this->app->tag([WeatherRecommendationFacts::class], DailyFactSource::TAG);
        $this->app->tag([WeatherInventory::class], DataInventory::TAG);
        $this->app->singleton(MetNorwayLocationforecast::class, static function (Application $app): MetNorwayLocationforecast {
            $agent = $app->make('config')->get('services.met_norway.user_agent');

            return new MetNorwayLocationforecast($app->make(Http::class), $app->make(Cache::class), is_string($agent) ? $agent : null);
        });
        $this->app->singleton(FmiOpenDataForecast::class, static fn(Application $app): FmiOpenDataForecast => new FmiOpenDataForecast(
            $app->make(Http::class),
            $app->make(Cache::class),
            (bool) $app->make('config')->get('services.fmi_open_data.enabled', true),
        ));
        $this->app->singleton(WeatherAlerts::class, static function (Application $app): WeatherAlerts {
            $feed = new ConditionalFeed($app->make(Http::class), $app->make(Cache::class));
            $config = $app->make('config');
            $agent = $config->get('services.met_norway.user_agent');

            return new WeatherAlerts(
                [
                    new FmiCapWarnings($feed, (bool) $config->get('services.fmi_open_data.enabled', true)),
                    new MetNorwayAlerts($feed, is_string($agent) ? $agent : null),
                ],
                $app->make(ProviderCalls::class),
                $app->make('db')->connection(),
            );
        });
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

        if ($this->app->runningInConsole()) {
            $this->commands([RefreshWeatherAlertsCommand::class]);
        }

        RateLimiter::for('weather', static fn(Request $request): Limit => Limit::perMinute(60)->by('weather:' . $request->ip()));
    }
}
