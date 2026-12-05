<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use App\Shared\Contracts\Providers\ImportedDatasetAccess;
use Illuminate\Database\ConnectionInterface;
use stdClass;

/**
 * Reads a waterbody's fused nearshore depth grid for the app (ADR-0062).
 *
 * Only depth ranges and the internal quality score leave the server; the per-cell
 * provenance band stays here (the customer decided users never see sources per cell).
 */
final readonly class DepthGridQueries
{
    /** Encoded cell value for "no data" in the depth arrays. */
    public const int NO_DATA = 65535;

    /** Encoded upper bound meaning "deeper than depth_min" (the bottom is not visible). */
    public const int DEEPER_THAN = 65534;

    private const int MAX_CM = 65533;

    public function __construct(private ConnectionInterface $db, private ImportedDatasetAccess $access) {}

    public function grid(string $waterbody): ?DepthGrid
    {
        $exists = $this->db->selectOne('SELECT 1 AS found FROM waterbodies WHERE id = ?', [$waterbody]);
        if (! $exists instanceof stdClass) {
            return null;
        }
        if (! $this->access->allows('fused-nearshore-v1')) {
            return new DepthGrid($waterbody, 'provider_disabled');
        }
        $tiles = $this->db->select(<<<'SQL'
            SELECT g.part, g.build_id, b.attribution, b.built_at, g.image_dates,
                g.processing->>'relief_version' AS relief_version,
                (g.processing->'relief_features')::text AS relief_features,
                ST_UpperLeftX(g.rast) AS origin_lon, ST_UpperLeftY(g.rast) AS origin_lat,
                ST_ScaleX(g.rast) AS cell_lon, -ST_ScaleY(g.rast) AS cell_lat,
                ST_Width(g.rast) AS width, ST_Height(g.rast) AS height,
                (SELECT array_agg(d.valarray::text ORDER BY d.nband) FROM ST_DumpValues(g.rast, ARRAY[1, 2, 3], false) d) AS bands
            FROM waterbody_depth_grids g JOIN depth_grid_builds b ON b.id = g.build_id
            WHERE g.waterbody_id = ?
            ORDER BY g.part
            SQL, [$waterbody]);
        if ($tiles === []) {
            return new DepthGrid($waterbody, 'no_data');
        }
        $out = [];
        $dates = [];
        $attribution = null;
        $builtAt = null;
        $profileRelief = null;
        $reliefCurrent = false;
        foreach ($tiles as $tile) {
            if (! $tile instanceof stdClass) {
                continue;
            }
            $bands = self::bands(is_string($tile->bands) ? $tile->bands : '');
            $width = is_numeric($tile->width) ? (int) $tile->width : 0;
            $height = is_numeric($tile->height) ? (int) $tile->height : 0;
            if (count($bands) !== 3 || count($bands[0]) !== $width * $height) {
                continue;
            }
            if (!$reliefCurrent && $tile->relief_version === (string) GridRelief::VERSION && is_string($tile->relief_features)) {
                $reliefCurrent = true;
                $features = GridRelief::validate(json_decode($tile->relief_features, true, 32, JSON_THROW_ON_ERROR));
                if ($features !== []) {
                    $profileRelief = ['revision' => hash('sha256', $tile->relief_features), 'features' => $features];
                }
            }
            $out[] = [
                'origin_lon' => self::float($tile->origin_lon),
                'origin_lat' => self::float($tile->origin_lat),
                'cell_lon' => self::float($tile->cell_lon),
                'cell_lat' => self::float($tile->cell_lat),
                'width' => $width,
                'height' => $height,
                ...self::encode($bands[0], $bands[1], $bands[2]),
            ];
            $decoded = json_decode(is_string($tile->image_dates) ? $tile->image_dates : '[]', true);
            foreach (is_array($decoded) ? $decoded : [] as $date) {
                if (is_string($date)) {
                    $dates[$date] = true;
                }
            }
            $attribution ??= is_string($tile->attribution) ? $tile->attribution : null;
            $builtAt ??= is_string($tile->built_at) ? $tile->built_at : null;
        }
        $dates = array_keys($dates);
        sort($dates);

        return new DepthGrid($waterbody, $out === [] ? 'no_data' : 'available', $out, $attribution, $builtAt, $dates === [] ? null : end($dates), $profileRelief, $reliefCurrent);
    }

    private static function float(mixed $value): float
    {
        return is_numeric($value) ? (float) $value : 0.0;
    }

    /**
     * Parses PostgreSQL's text form of an array of 2-D double arrays, row-major per band.
     *
     * @return list<list<float|null>>
     */
    private static function bands(string $text): array
    {
        // `{"{{1,2},{NULL,NaN}}","{{...}}"}`: one quoted 2-D array per band.
        preg_match_all('/"(\{[^"]*\})"/', $text, $matches);
        $out = [];
        foreach ($matches[1] as $band) {
            $values = [];
            foreach (explode(',', str_replace(['{', '}'], '', $band)) as $raw) {
                $values[] = ($raw === 'NULL' || $raw === 'NaN' || $raw === '') ? null : (float) $raw;
            }
            $out[] = $values;
        }

        return $out;
    }

    /**
     * Packs cells as base64 of zlib-compressed little-endian arrays: depth bounds in
     * centimetres (uint16), quality 0–100 (uint8, 0 = no data).
     *
     * @param list<float|null> $lo
     * @param list<float|null> $hi
     * @param list<float|null> $quality
     * @return array{depth_min_cm: string, depth_max_cm: string, quality: string}
     */
    private static function encode(array $lo, array $hi, array $quality): array
    {
        $min = $max = $q = '';
        foreach ($lo as $i => $low) {
            if ($low === null) {
                $min .= pack('v', self::NO_DATA);
                $max .= pack('v', self::NO_DATA);
                $q .= chr(0);

                continue;
            }
            $high = $hi[$i] ?? null;
            $min .= pack('v', min(self::MAX_CM, (int) round($low * 100)));
            $max .= pack('v', $high === null ? self::DEEPER_THAN : min(self::MAX_CM, (int) round(max($high, $low) * 100)));
            $q .= chr(max(1, min(100, (int) round($quality[$i] ?? 1))));
        }

        // Most cells of a tile are empty (only the nearshore strip has depths), so
        // zlib shrinks a lake from megabytes to tens of kilobytes.
        return [
            'depth_min_cm' => base64_encode((string) gzcompress($min, 6)),
            'depth_max_cm' => base64_encode((string) gzcompress($max, 6)),
            'quality' => base64_encode((string) gzcompress($q, 6)),
        ];
    }
}
