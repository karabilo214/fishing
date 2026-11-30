<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Resources;

use App\Modules\Waterbody\Application\WaterbodyDepths;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * @property WaterbodyDepths $resource
 */
final class WaterbodyDepthsResource extends JsonResource
{
    public function __construct(WaterbodyDepths $depths)
    {
        parent::__construct($depths);
    }

    /** @return array<string, mixed> */
    public function toArray(Request $request): array
    {
        $d = $this->resource;
        $features = [];
        foreach ($d->zones as $zone) {
            $features[] = [
                'type' => 'Feature',
                /** @var array<string, mixed> GeoJSON MultiPolygon */
                'geometry' => $zone['geometry'],
                'properties' => [
                    /** @var float */
                    'depth_min_m' => $zone['depth_min_m'],
                    /** @var float */
                    'depth_max_m' => $zone['depth_max_m'],
                    'dataset' => $zone['dataset'],
                ],
            ];
        }

        return [
            'waterbody_id' => $d->waterbodyId,
            /** A: measured detailed bathymetry; B: overall reported depth only; C: no measured depths. */
            'mode' => $d->mode->value,
            /** Depth data are never certified for navigation. */
            'not_for_navigation' => true,
            /** Overall average depth; "modelled" is a geostatistical estimate, not a survey. */
            'mean_depth' => $d->meanDepthM === null ? null : [
                'value_m' => $d->meanDepthM,
                'status' => (string) $d->meanDepthStatus,
                'source' => $d->meanDepthSource,
            ],
            /** Deepest measured class as a range; the exact maximum is not known from classes. */
            'deepest_zone' => $d->deepestZone(),
            'datasets' => $d->datasets,
            /** Measured depth classes dissolved per class (GeoJSON); empty unless mode A. */
            'zones' => ['type' => 'FeatureCollection', 'features' => $features],
        ];
    }
}
