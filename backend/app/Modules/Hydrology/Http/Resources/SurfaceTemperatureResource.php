<?php

declare(strict_types=1);

namespace App\Modules\Hydrology\Http\Resources;

use App\Modules\Hydrology\Domain\RiverTemperatureProfile;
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

        if ($profile instanceof RiverTemperatureProfile) {
            $validation = $profile->validation;
            $radius = $validation['empirical_radius_k'];
            return [
                'schema' => 'surface-temperature/v1', 'date' => $this->resource->date,
                'layer' => 'surface_mixed', 'method' => 'modelled', 'experimental' => true,
                'model_kind' => 'river_weather_response', 'model_version' => $profile->version,
                'freezing_possible' => $this->resource->prediction->freezingPossible,
                'temperature_k' => $value, 'reason' => $this->resource->prediction->reason,
                'weather_last_date' => $this->resource->weatherLastDate,
                'recent_forcing_method' => 'persistence_3_days', 'radiation_method' => 'not_used',
                'range_k' => $value === null ? null : ['lower' => max(273.15, $value - $radius), 'upper' => min(313.15, $value + $radius)],
                'validation' => [
                    'scope' => $validation['scope'], 'heldout_river_groups' => $validation['test_river_groups'],
                    'heldout_sites' => $validation['test_sites'], 'heldout_days' => $validation['test_days'],
                    'target_test_days' => $validation['target_test_days'], 'mae_k' => $validation['mae_k'],
                    'empirical_range_test_coverage' => $validation['empirical_range_test_coverage'],
                    'validated_for_this_waterbody' => false, 'winter_accuracy_validated' => false,
                    'flow_conditioned' => false, 'upstream_conditioned' => false,
                    'sensor_depth_known' => false, 'surface_layer_assumption' => 'mixed_stream',
                    'external_syke_spot_validation' => $profile->data['external_syke_spot_validation'],
                    'selection_audit' => $profile->data['selection_audit'],
                ],
                'sources' => [
                    ['id' => 'nasa-power-thermal-forcing', 'role' => 'atmospheric_forcing', 'attribution' => 'NASA Langley Research Center POWER Project'],
                    ['id' => 'usgs-river-temperature', 'role' => 'historical_calibration', 'attribution' => 'USGS Water Data'],
                    ['id' => 'syke-river-temperature', 'role' => 'external_validation', 'attribution' => 'SYKE, CC BY 4.0'],
                ],
            ];
        }
        return [
            'schema' => 'surface-temperature/v1',
            'date' => $this->resource->date,
            'layer' => 'surface_mixed',
            'method' => 'modelled',
            'experimental' => true,
            'model_version' => $profile->version,
            'freezing_possible' => $this->resource->prediction->freezingPossible,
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
