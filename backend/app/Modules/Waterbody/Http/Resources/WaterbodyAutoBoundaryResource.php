<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Resources;

use App\Modules\Waterbody\Application\WaterbodyAutoBoundary;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** @property WaterbodyAutoBoundary $resource */
final class WaterbodyAutoBoundaryResource extends JsonResource
{
    public function __construct(WaterbodyAutoBoundary $boundary)
    {
        parent::__construct($boundary);
    }

    /** @return array<string, mixed> */
    public function toArray(Request $request): array
    {
        $boundary = $this->resource;

        return [
            'schema_version' => 'waterbody-auto-boundary/v1',
            'waterbody_id' => $boundary->waterbodyId,
            'status' => $boundary->status,
            'reason' => $boundary->reason,
            'kind' => $boundary->kind,
            'source' => ['id' => $boundary->sourceId, 'record' => $boundary->sourceRecord],
            'basis' => $boundary->basis,
            /** Exact UTF-8 GeoJSON bytes; no map simplification. Hash this string before decoding. */
            'geometry_json' => $boundary->geometryJson,
            'geometry_sha256' => $boundary->geometrySha256,
            /** SHA-256 of JSON [waterbody_id, kind, source.id, source.record, geometry_sha256]. */
            'revision' => $boundary->revision,
        ];
    }
}
