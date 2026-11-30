<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Resources;

use App\Modules\Waterbody\Application\WaterbodyView;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * @property WaterbodyView $resource
 */
final class WaterbodyResource extends JsonResource
{
    public function __construct(WaterbodyView $view)
    {
        parent::__construct($view);
    }

    /** @return array<string, mixed> */
    public function toArray(Request $request): array
    {
        $w = $this->resource;

        return [
            'id' => $w->id,
            /** Many waterbodies have no name in the source; null is not replaced. */
            'name' => $w->name,
            /** Where the name comes from: the outline source, or a dataset that fills a missing one (e.g. SYKE). */
            'name_source' => $w->nameSource,
            'kind' => $w->kind,
            'country_code' => $w->countryCode,
            'area_m2' => $w->areaM2,
            'shore_length_m' => $w->shoreLengthM,
            /** Average depth; "modelled" means a geostatistical estimate, not a survey. */
            'depth_avg' => $w->depthAvgM === null ? null : ['value_m' => $w->depthAvgM, 'status' => (string) $w->depthAvgStatus],
            'volume' => $w->volumeM3 === null ? null : ['value_m3' => $w->volumeM3, 'status' => (string) $w->volumeStatus],
            'elevation_m' => $w->elevationM,
            'centroid' => ['latitude' => $w->centroidLatitude, 'longitude' => $w->centroidLongitude],
            'distance_m' => $w->distanceM,
            'geometry' => $w->geometry,
            'source' => ['id' => $w->source, 'record' => $w->sourceId],
        ];
    }
}
