<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Resources;

use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

final class DepthGridRequestResource extends JsonResource
{
    public function __construct(private readonly string $waterbodyId, private readonly string $status)
    {
        parent::__construct(null);
    }

    /** @return array<string, mixed> */
    public function toArray(Request $request): array
    {
        return [
            'waterbody_id' => $this->waterbodyId,
            /** pending: queued or computing; available: already computed; unavailable: computed recently, no depths; busy: workload unavailable, try later; quota_exhausted: daily allowance used; provider_disabled. */
            'status' => $this->status,
        ];
    }
}
