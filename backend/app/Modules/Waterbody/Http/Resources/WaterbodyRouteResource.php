<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Resources;

use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * @property array{waterbody_id: string, mode: string, route: array{distance_m: float, duration_s: float}|null, provider: string|null, attribution: string|null} $resource
 */
final class WaterbodyRouteResource extends JsonResource
{
    /** @param array{waterbody_id: string, mode: string, route: array{distance_m: float, duration_s: float}|null, provider: string|null, attribution: string|null} $route */
    public function __construct(array $route)
    {
        parent::__construct($route);
    }

    /** @return array<string, mixed> */
    public function toArray(Request $request): array
    {
        $r = $this->resource;

        return [
            'waterbody_id' => $r['waterbody_id'],
            /** driving, walking or cycling */
            'mode' => $r['mode'],
            /** To the nearest shore point; null when the provider knows no route. Zero when the start is on the water. */
            'route' => $r['route'] === null ? null : [
                /** @var float */
                'distance_m' => $r['route']['distance_m'],
                /** @var float */
                'duration_s' => $r['route']['duration_s'],
            ],
            /**
             * Registry id of the provider that answered; null when no request was needed.
             *
             * @var string|null
             */
            'provider' => $r['provider'],
            /** @var string|null */
            'attribution' => $r['attribution'],
        ];
    }
}
