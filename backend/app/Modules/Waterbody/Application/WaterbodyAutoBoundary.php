<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use JsonException;
use stdClass;

/** A source contour receipt, not a claim of exact physical shoreline accuracy. */
final readonly class WaterbodyAutoBoundary
{
    private function __construct(
        public string $waterbodyId,
        public string $kind,
        public string $sourceId,
        public string $sourceRecord,
        public string $status,
        public ?string $reason,
        public ?string $basis,
        public ?string $geometryJson,
        public ?string $geometrySha256,
        public ?string $revision,
    ) {}

    public static function fromStoredContour(string $id, string $kind, string $source, string $record, ?string $geometryJson): self
    {
        // The pinned HydroLAKES preparation/import pipeline retains complete
        // source features. Axes, rendered simplifications and other unverified
        // pipelines cannot silently acquire this receipt from their source name.
        if ($source !== 'hydrolakes-v10' || ! in_array($kind, ['lake', 'reservoir', 'regulated_lake'], true) || trim($record) === '' || $geometryJson === null) {
            return self::unavailable($id, $kind, $source, $record);
        }

        try {
            $geometry = json_decode($geometryJson, false, 512, JSON_THROW_ON_ERROR);
        } catch (JsonException) {
            return self::unavailable($id, $kind, $source, $record);
        }
        if (! $geometry instanceof stdClass || ($geometry->type ?? null) !== 'MultiPolygon'
            || ! self::validCoordinates($geometry->coordinates ?? null)) {
            return self::unavailable($id, $kind, $source, $record);
        }

        $digest = hash('sha256', $geometryJson);
        $revision = hash('sha256', json_encode([$id, $kind, $source, $record, $digest], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR));

        return new self($id, $kind, $source, $record, 'available', null, 'mapped_source_contour', $geometryJson, $digest, $revision);
    }

    /** Basic GeoJSON checks; the SQL read side also requires PostGIS topology validity. */
    private static function validCoordinates(mixed $polygons): bool
    {
        if (! is_array($polygons) || $polygons === []) {
            return false;
        }
        foreach ($polygons as $polygon) {
            if (! is_array($polygon) || $polygon === []) {
                return false;
            }
            foreach ($polygon as $ring) {
                if (! is_array($ring) || count($ring) < 4) {
                    return false;
                }
                $first = null;
                $previous = null;
                $area = 0.0;
                foreach ($ring as $point) {
                    if (! is_array($point) || count($point) !== 2 || ! array_is_list($point)
                        || (! is_int($point[0]) && ! is_float($point[0]))
                        || (! is_int($point[1]) && ! is_float($point[1]))) {
                        return false;
                    }
                    $coordinate = [(float) $point[0], (float) $point[1]];
                    if (! is_finite($coordinate[0]) || ! is_finite($coordinate[1])
                        || abs($coordinate[0]) > 180 || abs($coordinate[1]) > 90) {
                        return false;
                    }
                    $first ??= $coordinate;
                    if ($previous !== null) {
                        $area += ($previous[0] - $first[0]) * ($coordinate[1] - $first[1])
                            - ($coordinate[0] - $first[0]) * ($previous[1] - $first[1]);
                    }
                    $previous = $coordinate;
                }
                if ($first !== $previous || $area === 0.0) {
                    return false;
                }
            }
        }

        return true;
    }

    private static function unavailable(string $id, string $kind, string $source, string $record): self
    {
        return new self($id, $kind, $source, $record, 'unavailable', 'source_contour_unavailable', null, null, null, null);
    }
}
