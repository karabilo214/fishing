<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Resources;

use App\Modules\Waterbody\Application\DepthGrid;
use App\Modules\Waterbody\Application\DepthGridQueries;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * @property DepthGrid $resource
 */
final class DepthGridResource extends JsonResource
{
    public function __construct(DepthGrid $grid)
    {
        parent::__construct($grid);
    }

    /** @return array<string, mixed> */
    public function toArray(Request $request): array
    {
        $g = $this->resource;

        return [
            'waterbody_id' => $g->waterbodyId,
            /**
             * available: tiles carry depths; not_computed: ask POST .../depth-grid/request;
             * pending: queued or computing; unavailable: computed, no depths found; provider_disabled.
             */
            'status' => $g->status,
            /** Depth data are never certified for navigation. */
            'not_for_navigation' => true,
            /** One general credit line for all sources used; sources are not shown per cell. */
            'attribution' => $g->attribution,
            'built_at' => $g->builtAt,
            /** Newest satellite image used, YYYY-MM-DD. */
            'latest_image_date' => $g->latestImageDate,
            /** False for a previously generated grid without the relief algorithm. */
            'relief_current' => $g->reliefCurrent,
            /** Optional relief supported by the same grid and its depth intervals. */
            'profile_relief' => $g->profileRelief,
            'encoding' => [
                /** Cells are row-major from the north-west corner of each tile. */
                'order' => 'row_major_from_north_west',
                /** Depth bounds: base64 of zlib-compressed little-endian uint16 centimetres. */
                'depth' => 'zlib_uint16le_cm_base64',
                /** @var int */
                'no_data' => DepthGridQueries::NO_DATA,
                /** In depth_max_cm: the bottom is not visible, depth is deeper than depth_min_cm. */
                /** @var int */
                'deeper_than' => DepthGridQueries::DEEPER_THAN,
                /** Quality: base64 of zlib-compressed uint8 0–100 for choosing a casting square; 0 = no data. */
                'quality' => 'zlib_uint8_base64',
            ],
            /** @var list<array{origin_lon: float, origin_lat: float, cell_lon: float, cell_lat: float, width: int, height: int, depth_min_cm: string, depth_max_cm: string, quality: string}> */
            'tiles' => $g->tiles,
        ];
    }
}
