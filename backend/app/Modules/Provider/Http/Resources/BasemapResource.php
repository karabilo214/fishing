<?php

declare(strict_types=1);

namespace App\Modules\Provider\Http\Resources;

use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * @property array{id: string, style_url: string, attribution: string, offline: array{max_tiles: int|null, max_bytes: int|null, max_parallel: int|null}} $resource
 */
final class BasemapResource extends JsonResource
{
    /** @param array{id: string, style_url: string, attribution: string, offline: array{max_tiles: int|null, max_bytes: int|null, max_parallel: int|null}} $basemap */
    public function __construct(array $basemap)
    {
        parent::__construct($basemap);
    }

    /** @return array<string, mixed> */
    public function toArray(Request $request): array
    {
        $map = $this->resource;

        return [
            'id' => $map['id'],
            /** MapLibre style JSON URL. */
            'style_url' => $map['style_url'],
            /** Must stay visible on the map. */
            'attribution' => $map['attribution'],
            /** Limits for offline downloads; null means the provider sets none. */
            'offline' => [
                /** @var int|null */
                'max_tiles' => $map['offline']['max_tiles'],
                /** @var int|null */
                'max_bytes' => $map['offline']['max_bytes'],
                /** @var int|null */
                'max_parallel' => $map['offline']['max_parallel'],
            ],
        ];
    }
}
