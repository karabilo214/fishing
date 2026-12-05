<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Resources;

use App\Modules\Waterbody\Application\DepthGrid;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

final class DepthTilesResource extends JsonResource
{
    /** @param list<array{key:string,status:string,modelled:bool,grid:?DepthGrid}> $tiles */
    public function __construct(
        private readonly string $waterbody,
        private readonly array $tiles,
        private readonly bool $fusedEnabled,
        private readonly bool $modelEnabled,
    ) {
        parent::__construct(null);
    }

    /** @return array<string,mixed> */
    public function toArray(Request $request): array
    {
        return [
            'waterbody_id' => $this->waterbody,
            /** @var bool The fused provider may be read and queued. */
            'fused_enabled' => $this->fusedEnabled,
            /** @var bool GLOBathy fallback may be served. */
            'model_enabled' => $this->modelEnabled,
            /** @var list<array{key:string,status:'pending'|'busy'|'quota_exhausted'|'available'|'unavailable'|'outside_waterbody'|'provider_disabled',modelled:bool,grid:DepthGridResource|null}> */
            'tiles' => array_map(static fn(array $tile): array => [
                'key' => $tile['key'],
                /** pending, busy, quota_exhausted, available, unavailable, provider_disabled or outside_waterbody */
                'status' => $tile['status'],
                'modelled' => $tile['modelled'],
                'grid' => $tile['grid'] === null ? null : new DepthGridResource($tile['grid']),
            ], $this->tiles),
        ];
    }
}
