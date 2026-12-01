<?php

declare(strict_types=1);

namespace App\Modules\Hydrology\Application;

use App\Modules\Hydrology\Domain\RiverTemperatureModel;
use App\Modules\Hydrology\Domain\RiverTemperatureProfile;
use App\Modules\Hydrology\Domain\SurfaceTemperatureAssessment;
use App\Modules\Hydrology\Domain\SurfaceTemperatureModel;
use App\Modules\Hydrology\Domain\SurfaceTemperaturePrediction;
use App\Modules\Hydrology\Domain\SurfaceTemperatureProfile;
use App\Modules\Hydrology\Domain\ThermalForcing;
use App\Modules\Hydrology\Infrastructure\NasaPower;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Providers\ProviderCache;
use App\Shared\Contracts\Providers\ProviderCalls;
use App\Shared\Contracts\Providers\ProviderDefinition;
use App\Shared\Contracts\Providers\ProviderKind;
use App\Shared\Contracts\Providers\ProviderUnavailable;
use DateTimeImmutable;
use DateTimeZone;

/** Public, experimental daily surface estimates; never a fishing-depth measurement. */
final readonly class SurfaceTemperatures
{
    public function __construct(
        private NasaPower $forcing,
        private ProviderCalls $calls,
        private ProviderCache $cache,
        private SurfaceTemperatureModel $model,
        private SurfaceTemperatureProfile $profile,
        private RiverTemperatureModel $riverModel,
        private RiverTemperatureProfile $riverProfile,
    ) {}

    public function at(GeoPoint $location, string $kind, DateTimeImmutable $now): SurfaceTemperatureAssessment
    {
        $target = $now->setTimezone(new DateTimeZone('UTC'))->setTime(0, 0);
        $date = $target->format('Y-m-d');
        if ($kind === 'river') {
            return $this->river($location, $target);
        }
        $weatherLastDate = $target->modify('-8 days')->format('Y-m-d');
        if (! in_array($kind, ['lake', 'reservoir', 'regulated_lake', 'pond'], true)) {
            return new SurfaceTemperatureAssessment(new SurfaceTemperaturePrediction(null, 'waterbody_type_unsupported'), $date, $weatherLastDate, $this->profile);
        }
        // POWER has coarse grids. Rounding improves reuse and does not expose exact positions.
        $at = new GeoPoint(round($location->latitude, 1), round($location->longitude, 1));
        $key = sprintf('thermal:fao56:v2:%.1f:%.1f:%s', $at->latitude, $at->longitude, $date);
        try {
            /** @var array<string, list<float>> $plain */
            $plain = $this->cache->remember('hydrology', $key, function () use ($at, $target): array {
                $weather = $this->calls->call(
                    ProviderKind::Weather,
                    $at,
                    'thermal_forcing',
                    fn(ProviderDefinition $p): array => $this->forcing->history($at, $target, $p->timeoutSeconds),
                    [NasaPower::ID],
                )->value;

                return array_map(static fn(ThermalForcing $f): array => [
                    $f->airTemperatureK, $f->relativeHumidity, $f->wind10m,
                    $f->surfacePressurePa, $f->shortwaveDown, $f->longwaveDown,
                ], $weather);
            });
        } catch (ProviderUnavailable) {
            return new SurfaceTemperatureAssessment(new SurfaceTemperaturePrediction(null, 'provider_unavailable'), $date, $weatherLastDate, $this->profile);
        }
        $weather = array_map(static fn(array $values): ThermalForcing => new ThermalForcing(...$values), $plain);

        return new SurfaceTemperatureAssessment($this->model->predict($weather, $target), $date, $weatherLastDate, $this->profile);
    }

    private function river(GeoPoint $location, DateTimeImmutable $target): SurfaceTemperatureAssessment
    {
        $date = $target->format('Y-m-d');
        $weatherLastDate = $target->modify('-4 days')->format('Y-m-d');
        $at = new GeoPoint(round($location->latitude, 1), round($location->longitude, 1));
        $key = sprintf('thermal:river:v1:%.1f:%.1f:%s', $at->latitude, $at->longitude, $date);
        try {
            /** @var array<string, list<float>> $weather */
            $weather = $this->cache->remember('hydrology', $key, fn(): array => $this->calls->call(
                ProviderKind::Weather,
                $at,
                'river_thermal_forcing',
                fn(ProviderDefinition $p): array => $this->forcing->meteorology($at, $target, $p->timeoutSeconds, 3),
                [NasaPower::ID],
            )->value);
            $prediction = $this->riverModel->predict($weather, $target, $at->latitude, $this->riverProfile);
        } catch (ProviderUnavailable) {
            $prediction = new SurfaceTemperaturePrediction(null, 'provider_unavailable');
        }
        return new SurfaceTemperatureAssessment($prediction, $date, $weatherLastDate, $this->riverProfile);
    }
}
