<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use InvalidArgumentException;

/** Geometry derived by the worker from the same revision as the depth tiles. */
final class GridRelief
{
    public const int VERSION = 1;

    /** @return list<array<string,mixed>> */
    public static function validate(mixed $raw): array
    {
        if (!is_array($raw) || !array_is_list($raw) || count($raw) > 200) {
            throw new InvalidArgumentException('Invalid grid relief collection.');
        }
        $features = [];
        foreach ($raw as $feature) {
            $geometry = is_array($feature) ? ($feature['geometry'] ?? null) : null;
            $properties = is_array($feature) ? ($feature['properties'] ?? null) : null;
            $type = is_array($geometry) ? ($geometry['type'] ?? null) : null;
            $kind = is_array($properties) ? ($properties['kind'] ?? null) : null;
            if (!is_array($feature) || ($feature['type'] ?? null) !== 'Feature' || !is_array($geometry)
                || !(($type === 'Point' && $kind === 'slope_break_candidate') || ($type === 'LineString' && $kind === 'channel_axis_candidate'))) {
                throw new InvalidArgumentException('Invalid grid relief feature.');
            }
            $coordinates = $geometry['coordinates'] ?? null;
            $points = $type === 'Point' ? [$coordinates] : $coordinates;
            if (!is_array($points) || !array_is_list($points) || count($points) !== ($type === 'Point' ? 1 : 2)) {
                throw new InvalidArgumentException('Invalid grid relief geometry.');
            }
            foreach ($points as $point) {
                if (!is_array($point) || !array_is_list($point) || count($point) !== 2
                    || !(is_int($point[0]) || is_float($point[0])) || !(is_int($point[1]) || is_float($point[1]))
                    || !is_finite((float) $point[0]) || !is_finite((float) $point[1]) || abs($point[0]) > 180 || abs($point[1]) > 90) {
                    throw new InvalidArgumentException('Invalid grid relief coordinate.');
                }
            }
            $features[] = [
                'type' => 'Feature', 'geometry' => ['type' => $type, 'coordinates' => $coordinates],
                'properties' => ['kind' => $kind],
            ];
        }

        return $features;
    }
}
