<?php

declare(strict_types=1);

namespace App\Modules\Hydrology;

use App\Modules\Hydrology\Domain\RiverTemperatureProfile;
use App\Modules\Hydrology\Domain\SurfaceHeatBudget;
use App\Modules\Hydrology\Domain\SurfaceTemperatureModel;
use App\Modules\Hydrology\Domain\SurfaceTemperatureProfile;
use App\Shared\Infrastructure\Modules\ModuleServiceProvider;
use Illuminate\Cache\RateLimiting\Limit;
use Illuminate\Contracts\Foundation\Application;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\RateLimiter;
use LogicException;

final class HydrologyServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        $this->app->singleton(RiverTemperatureProfile::class, static function (): RiverTemperatureProfile {
            $raw = file_get_contents(resource_path('data/river_water_temperature.json'));
            return RiverTemperatureProfile::fromJson(is_string($raw) ? $raw : throw new LogicException('River temperature profile missing.'));
        });
        // Learned on SYKE 2023, interval calibrated on 2024; independent lakes in 2025.
        // Full provenance and reproducible export: docs/WATER_TEMPERATURE.md.
        $this->app->singleton(SurfaceTemperatureProfile::class, static function (): SurfaceTemperatureProfile {
            $raw = file_get_contents(resource_path('data/water_temperature.json'));

            return SurfaceTemperatureProfile::fromJson(is_string($raw) ? $raw : throw new LogicException('Water temperature profile missing.'));
        });
        $this->app->singleton(SurfaceTemperatureModel::class, static function (Application $app): SurfaceTemperatureModel {
            $profile = $app->make(SurfaceTemperatureProfile::class);

            return new SurfaceTemperatureModel(new SurfaceHeatBudget($profile->depthM, $profile->exchangeCoefficient), $profile->biasCorrectionK, $profile->energyWeight, $profile->airMemoryDays);
        });
    }

    public function boot(): void
    {
        parent::boot();

        RateLimiter::for('hydrology', static fn(Request $request): Limit => Limit::perMinute(30)->by('hydrology:' . $request->ip()));
    }
}
