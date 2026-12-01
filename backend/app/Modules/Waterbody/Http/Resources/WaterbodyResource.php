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
            /** Light outline for a silhouette (GeoJSON MultiPolygon, ~100 vertices); small islands may be missing. */
            'outline_preview' => $w->outlinePreview,
            /**
             * Picture from an open source: a photo before a satellite view; null when none yet.
             * `url` is relative to the API root (/api/v1).
             * The credit line must be shown with it.
             *
             * @var array{url: string, kind: 'photo'|'satellite', width: int, height: int, source: string, author: string|null, licence: string, licence_url: string|null, attribution: string, captured_on: string|null}|null
             */
            'image' => $w->image === null ? null : [
                // Relative to the API root, so every client resolves it against the base URL it uses.
                'url' => '/waterbodies/' . $w->id . '/images/' . $w->image->kind . '?v=' . substr($w->image->sha256, 0, 12),
                'kind' => $w->image->kind,
                'width' => $w->image->width,
                'height' => $w->image->height,
                'source' => $w->image->source,
                'author' => $w->image->author,
                'licence' => $w->image->licence,
                'licence_url' => $w->image->licenceUrl,
                'attribution' => $w->image->attribution,
                'captured_on' => $w->image->capturedOn,
            ],
            'distance_m' => $w->distanceM,
            'geometry' => $w->geometry,
            'source' => ['id' => $w->source, 'record' => $w->sourceId],
        ];
    }
}
