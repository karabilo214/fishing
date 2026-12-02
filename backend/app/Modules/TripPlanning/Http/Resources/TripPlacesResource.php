<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Http\Resources;

use App\Modules\TripPlanning\Domain\TripPlaceCandidates;
use App\Shared\Contracts\TripPlanning\TripPlace;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** @mixin TripPlaceCandidates */
final class TripPlacesResource extends JsonResource
{
    /** @return array{places:list<array{point:array{latitude:float,longitude:float},label:string|null,label_kind:string|null,timezone_id:string|null,source_id:string,source_record_id:string|null,attribution:string,selection:string}>} */
    public function toArray(Request $request): array
    {
        /** @var TripPlaceCandidates $candidates */
        $candidates = $this->resource;
        return ['places' => array_map(static fn(TripPlace $place): array => [
            'point' => ['latitude' => $place->point->latitude, 'longitude' => $place->point->longitude],
            'label' => $place->label, 'label_kind' => $place->labelKind, 'timezone_id' => $place->timezoneId,
            'source_id' => $place->sourceId, 'source_record_id' => $place->sourceRecordId, 'attribution' => $place->attribution, 'selection' => $place->selection,
        ], $candidates->places)];
    }
}
