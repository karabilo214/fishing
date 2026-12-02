<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Http\Resources;

use App\Modules\TripPlanning\Domain\TripDraftRecord;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** @mixin TripDraftRecord */
final class TripDraftResource extends JsonResource
{
    /** @return array{id:string,version:int,input:object,created_at:string,updated_at:string} */
    public function toArray(Request $request): array
    {
        /** @var TripDraftRecord $record */
        $record = $this->resource;

        return [
            'id' => $record->id,
            'version' => $record->version,
            /** @var array{origin?:array{latitude:float,longitude:float,timezone?:string|null,label?:string|null,source_id?:string|null,source_record_id?:string|null,attribution?:string|null,selection?:string|null,label_kind?:string|null}|null,destination?:array{latitude:float,longitude:float,timezone?:string|null,label?:string|null,source_id?:string|null,source_record_id?:string|null,attribution?:string|null,selection?:string|null,label_kind?:string|null}|null,departure_date?:string|null,planned_travel_seconds?:int|null,stay?:array{start_date?:string,end_exclusive_date?:string}|null} Persisted optional draft fields, with explicit null clearing. */
            'input' => (object) $record->input,
            'created_at' => $record->createdAt,
            'updated_at' => $record->updatedAt,
        ];
    }
}
