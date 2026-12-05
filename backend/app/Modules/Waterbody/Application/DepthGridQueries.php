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
            WHERE g.waterbody_id = ? AND g.tile_key IS NULL
            ORDER BY g.part
            SQL, [$waterbody]);
        return self::decode($waterbody, $tiles);
    }

    public function covers(string $waterbody, DepthTileKey $tile): bool
    {
        $row = $this->db->selectOne(
            'SELECT ST_Intersects(geom, ST_MakeEnvelope(?, ?, ?, ?, 4326)) AS covered FROM waterbodies WHERE id = ?',
            [...$tile->bounds(), $waterbody],
        );

        return $row instanceof stdClass && $row->covered === true;
    }

    public function scoped(string $waterbody, DepthTileKey $tile, bool $legacy = false): DepthGrid
    {
        $rows = $this->db->select(<<<'SQL'
            WITH area AS (SELECT ST_MakeEnvelope(?, ?, ?, ?, 4326) AS geom),
            clipped AS (
                SELECT g.part, g.image_dates, b.attribution, b.built_at,
                    CASE WHEN g.tile_key IS NOT NULL THEN g.processing->>'relief_version' END AS relief_version,
                    CASE WHEN g.tile_key IS NOT NULL THEN (g.processing->'relief_features')::text END AS relief_features,
                    ST_Clip(g.rast, area.geom, true) AS rast
                FROM area CROSS JOIN waterbody_depth_grids g JOIN depth_grid_builds b ON b.id = g.build_id
                WHERE g.waterbody_id = ? AND g.tile_key IS NOT DISTINCT FROM ?::varchar
                    AND ST_ConvexHull(g.rast) && area.geom AND ST_Intersects(ST_ConvexHull(g.rast), area.geom)
            )
            SELECT attribution, built_at, image_dates, relief_version, relief_features,
                NOT EXISTS (SELECT 1 FROM ST_ValueCount(rast, 4, true) counts WHERE counts.value BETWEEN 1 AND 5) AS model_only,
                ST_UpperLeftX(rast) AS origin_lon, ST_UpperLeftY(rast) AS origin_lat,
                ST_ScaleX(rast) AS cell_lon, -ST_ScaleY(rast) AS cell_lat,
                ST_Width(rast) AS width, ST_Height(rast) AS height,
                (SELECT array_agg(d.valarray::text ORDER BY d.nband) FROM ST_DumpValues(rast, ARRAY[1, 2, 3], false) d) AS bands
            FROM clipped WHERE rast IS NOT NULL ORDER BY part
            SQL, [...$tile->bounds(), $waterbody, $legacy ? null : $tile->key]);

        return self::decode($waterbody, $rows);
    }

    public function model(string $waterbody, DepthTileKey $tile): DepthGrid
    {
        if (! $this->access->allows('globathy-v1')) {
            return new DepthGrid($waterbody, 'provider_disabled');
        }
        $rows = $this->db->select(<<<'SQL'
            WITH area AS (SELECT ST_MakeEnvelope(?, ?, ?, ?, 4326) AS geom),
            clipped AS (
                SELECT r.tile_number, d.attribution, ST_Clip(r.rast, area.geom, true) AS rast
                FROM area CROSS JOIN waterbody_bathymetry_rasters r JOIN bathymetry_datasets d ON d.id = r.dataset_id
                WHERE r.waterbody_id = ? AND r.dataset_id = 'globathy-v1'
                    AND ST_ConvexHull(r.rast) && area.geom AND ST_Intersects(ST_ConvexHull(r.rast), area.geom)
            )
            SELECT attribution, NULL AS built_at, '[]' AS image_dates, NULL AS relief_version, NULL AS relief_features,
                ST_UpperLeftX(rast) AS origin_lon, ST_UpperLeftY(rast) AS origin_lat,
                ST_ScaleX(rast) AS cell_lon, -ST_ScaleY(rast) AS cell_lat,
                ST_Width(rast) AS width, ST_Height(rast) AS height,
                (SELECT array_agg(d.valarray::text ORDER BY d.nband) FROM ST_DumpValues(rast, ARRAY[1], true) d) AS bands
            FROM clipped WHERE rast IS NOT NULL ORDER BY tile_number
            SQL, [...$tile->bounds(), $waterbody]);

        return self::decode($waterbody, $rows, true);
    }

    /** @param array<mixed> $tiles */
    private static function decode(string $waterbody, array $tiles, bool $model = false): DepthGrid
    {
        $out = [];
        $dates = [];
        $attribution = null;
        $builtAt = null;
        $profileRelief = null;
        $reliefCurrent = false;
        $modelOnly = true;
        foreach ($tiles as $tile) {
            if (! $tile instanceof stdClass) {
                continue;
            }
            $bands = self::bands(is_string($tile->bands) ? $tile->bands : '');
            $width = is_numeric($tile->width) ? (int) $tile->width : 0;
            $height = is_numeric($tile->height) ? (int) $tile->height : 0;
            if (count($bands) !== ($model ? 1 : 3) || count($bands[0]) !== $width * $height
                || ! array_filter($bands[0], static fn(?float $value): bool => $value !== null)) {
                continue;
            }
            if ($model) {
                // Same uncertainty fallback as FusedGridOptions. Model-only cells are
                // rendered as estimates and excluded from casting-square selection.
                $bands = [
                    array_map(static fn(?float $value): ?float => $value === null ? null : 0.5 * $value, $bands[0]),
                    array_map(static fn(?float $value): ?float => $value === null ? null : 1.5 * $value, $bands[0]),
                    array_fill(0, $width * $height, 1.0),
                ];
            }
            if (!$reliefCurrent && $tile->relief_version === (string) GridRelief::VERSION && is_string($tile->relief_features)) {
                $reliefCurrent = true;
                $features = GridRelief::validate(json_decode($tile->relief_features, true, 32, JSON_THROW_ON_ERROR));
                if ($features !== []) {
                    $profileRelief = ['revision' => hash('sha256', $tile->relief_features), 'features' => $features];
                }
            }
            $modelOnly = $modelOnly && ($model || ($tile->model_only ?? null) === true);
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

        return new DepthGrid($waterbody, $out === [] ? 'no_data' : 'available', $out, $attribution, $builtAt, $dates === [] ? null : end($dates), $profileRelief, $reliefCurrent, $out !== [] && $modelOnly);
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
