<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Resources;

use App\Modules\Waterbody\Application\ModelDepthSample;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** @property ModelDepthSample $resource */
final class ModelDepthResource extends JsonResource
{
    public function __construct(ModelDepthSample $sample)
    {
        parent::__construct($sample);
    }

    /** @return array<string, mixed> */
    public function toArray(Request $request): array
    {
        $sample = $this->resource;

        return [
            'waterbody_id' => $sample->waterbodyId,
            /** modelled, no_data, outside_waterbody or provider_disabled; never measured. */
            'status' => $sample->status,
            'depth_m' => $sample->depthM,
            /** Spatial cell size is not an estimate of the model's accuracy. */
            'cell_width_m' => $sample->cellWidthM,
            'cell_height_m' => $sample->cellHeightM,
            'dataset' => $sample->dataset,
            'resampling' => $sample->resampling,
            'attribution' => $sample->attribution,
            'licence' => $sample->licence,
            'vertical_reference' => $sample->verticalReference,
            'suitable_for_precise_cast' => false,
            'not_for_navigation' => true,
        ];
    }
}
