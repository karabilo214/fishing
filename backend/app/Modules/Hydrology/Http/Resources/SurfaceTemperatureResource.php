<?php

declare(strict_types=1);

namespace App\Modules\Hydrology\Http\Resources;

use App\Modules\Hydrology\Domain\SurfaceTemperatureAssessment;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** @property SurfaceTemperatureAssessment $resource */
final class SurfaceTemperatureResource extends JsonResource
{
    public function __construct(SurfaceTemperatureAssessment $assessment)
    {
        parent::__construct($assessment);
    }

    /** @return array<string, mixed> */
    public function toArray(Request $request): array
    {
        $value = $this->resource->prediction->temperatureK;
        $profile = $this->resource->profile;

        return [
            'schema' => 'surface-temperature/v1',
            'date' => $this->resource->date,
            'layer' => 'surface_mixed',
            'method' => 'modelled',
            'experimental' => true,
            'model_version' => $profile->version,
            'temperature_k' => $value,
            'reason' => $this->resource->prediction->reason,
            'weather_last_date' => $this->resource->weatherLastDate,
            'recent_forcing_method' => 'persistence_7_days',
            'radiation_method' => 'fao56_from_daily_weather',
            /** Empirical regional residual range; not a guaranteed confidence interval. */
            'range_k' => $value === null ? null : [
                'lower' => max(273.15, $value - $profile->empiricalRadiusK),
                'upper' => min(313.15, $value + $profile->empiricalRadiusK),
            ],
            'validation' => [
                'scope' => 'Finnish lake surface, June 15 to September 30',
                'heldout_lakes' => $profile->testLakes,
                'heldout_days' => $profile->testDays,
                'mae_k' => $profile->maeK,
                'empirical_range_test_coverage' => $profile->testCoverage,
                'validated_for_this_waterbody' => false,
                'small_pond_accuracy_validated' => false,
                'winter_accuracy_validated' => false,
            ],
            'sources' => [
                ['id' => 'nasa-power-thermal-forcing', 'role' => 'atmospheric_forcing', 'attribution' => 'NASA Langley Research Center POWER Project'],
                ['id' => 'syke-surface-water-temperature', 'role' => 'historical_calibration', 'attribution' => 'SYKE, CC BY 4.0'],
            ],
        ];
    }
}
