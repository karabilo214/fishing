<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Resources;

use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

final class WaterbodyFishResource extends JsonResource
{
    /** @return array<string,mixed> */
    public function toArray(Request $request): array
    {
        /** @var array{waterbody_id:string,status:string,species:list<array{scientific_name:string,evidence:list<array<string,mixed>>}>,checked_at:string,truncated:bool,reason?:string,basin:array{id:string,name:string,realm:string,dataset_id:string,matching:string,data_date:string}|null,basin_species:list<array{scientific_name:string,biological_species_id:string|null,family:string,presence_scope:string,evidence:list<array<string,mixed>>}>,basin_reason:string|null,basin_policy:string,basin_excluded_count:int,geography?:array<string,mixed>|null} $row */
        $row = $this->resource;

        return [
            /** @var string */
            'waterbody_id' => $row['waterbody_id'],
            /** @var string */
            'status' => $row['status'],
            /**
             * Direct waterbody evidence, separate from basin context.
             * @var array<int, array{scientific_name: string, evidence: array<int, array<string, mixed>>}>
             */
            'species' => $row['species'],
            /** @var string */
            'checked_at' => $row['checked_at'],
            /** @var bool */
            'truncated' => $row['truncated'],
            /** @var string|null */
            'reason' => $row['reason'] ?? null,
            /** @var array{id: string, name: string, realm: string, dataset_id: string, matching: string, data_date: string}|null */
            'basin' => $row['basin'],
            /**
             * Does not assert presence in the selected waterbody.
             * @var array<int, array{scientific_name: string, biological_species_id: string|null, family: string, presence_scope: string, evidence: array<int, array<string, mixed>>}>
             */
            'basin_species' => $row['basin_species'],
            /** @var string|null */
            'basin_reason' => $row['basin_reason'],
            /** @var string */
            'basin_policy' => $row['basin_policy'],
            /** @var int */
            'basin_excluded_count' => $row['basin_excluded_count'],
            /** @var array<string,mixed>|null */
            'geography' => $row['geography'] ?? null,
        ];
    }
}
