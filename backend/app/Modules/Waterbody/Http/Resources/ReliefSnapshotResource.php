<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Resources;

use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

final class ReliefSnapshotResource extends JsonResource
{
    /** @param array<string,mixed> $snapshot */
    public function __construct(private readonly array $snapshot)
    {
        parent::__construct($snapshot);
    }

    /** @return array<string,mixed> */
    public function toArray(Request $request): array
    {
        return [
            /** @var 'measured-relief-snapshot/v1'|'measured-relief-snapshot/v2' */
            'schema_version' => $this->snapshot['schema_version'],
            /** @var string */
            'scope_key' => $this->snapshot['scope_key'],
            /** @var array<string,mixed>|null */
            'scope' => $this->snapshot['scope'],
            /** @var list<array{key:string,kind:string,lake_ref:string,survey_ref:string,zone_count:int,within_zone_budget:bool}> */
            'available_scopes' => $this->snapshot['available_scopes'],
            'waterbody_id' => $this->snapshot['waterbody_id'], 'dataset_id' => $this->snapshot['dataset_id'],
            /** current is input consistency, not the age or field accuracy of the survey. */
            /** @var 'current'|'not_built'|'stale'|'provider_disabled'|'unsupported_source'|'unavailable'|'delivery_too_large' */
            'status' => $this->snapshot['status'],
            /** @var string|null */
            'built_at' => $this->snapshot['built_at'],
            /** @var string|null */
            'revision' => $this->snapshot['revision'],
            'not_for_navigation' => true,
            /** @var array<string,mixed>|null The validated measured-relief-artifact/v2 or scoped v3, only when current. */
            'artifact' => $this->snapshot['artifact'],
        ];
    }
    public function withResponse(Request $request, JsonResponse $response): void
    {
        $response->headers->set('Cache-Control', 'no-store');
    }

}
