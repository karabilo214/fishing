<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Resources;

use App\Modules\Waterbody\Application\BathymetryObservationPage;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** @property BathymetryObservationPage $resource */
final class BathymetryObservationsResource extends JsonResource
{
    public function __construct(BathymetryObservationPage $page)
    {
        parent::__construct($page);
    }

    /** @return array<string, mixed> */
    public function toArray(Request $request): array
    {
        $page = $this->resource;

        return [
            'waterbody_id' => $page->waterbodyId,
            /** Published measured points and contours, not interpolated areas. */
            'observations' => ['type' => 'FeatureCollection', 'features' => $page->features],
            'next_cursor' => $page->nextCursor,
            'withheld_observations' => $page->withheldObservations,
            'source_enabled' => $page->sourceEnabled,
            /** A sounding or contour alone does not establish precise casting coverage. */
            'suitable_for_precise_cast' => false,
            'not_for_navigation' => true,
        ];
    }
}
