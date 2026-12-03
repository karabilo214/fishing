<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Http\Resources;

use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** Encrypted-at-rest, owner-only device history; never a verified AI/provider projection. */
final class FishingHistoryResource extends JsonResource
{
    /** @return array<string,mixed> */
    public function toArray(Request $request): array
    {
        /** @var array<string,mixed> $data */
        $data = $this->resource;
        return $data;
    }
}
