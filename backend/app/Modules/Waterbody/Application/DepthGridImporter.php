<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use Closure;
use Illuminate\Database\ConnectionInterface;
use InvalidArgumentException;
use stdClass;

/**
 * Imports fused nearshore depth grids (`fused-nearshore-v1`, docs/BATHYMETRY.md).
 *
 * Each line carries one ≤256×256 GeoTIFF tile with four bands: depth_min_m, depth_max_m
 * (NaN = deeper than depth_min_m), internal quality 0–100 and internal provenance 0–6.
 * Tiles are joined to waterbodies by their exact source key, never by geometry guesses.
 * A build replaces the waterbodies it contains atomically; others keep their grids.
 */
final readonly class DepthGridImporter
{
    public const string BUILD_PREFIX = 'fused-nearshore-v1';

    private const array SOURCES = ['hydrolakes-v10', 'osm-rivers'];

    private const int BATCH_BYTES = 4 * 1024 * 1024;

    public function __construct(private ConnectionInterface $db) {}

    /**
     * @param iterable<int, string> $lines
     * @param (Closure(int): void)|null $progress
     * @return array{build: string, waterbodies: int, tiles: int}
     */
    public function import(iterable $lines, string $fileSha256, ?Closure $progress = null, ?DepthTileKey $scope = null, ?string $waterbody = null): array
    {
        if (preg_match('/^[a-f0-9]{64}$/D', $fileSha256) !== 1 || ($scope === null) !== ($waterbody === null)) {
            throw new InvalidArgumentException('File checksum required.');
        }

        return $this->db->transaction(function () use ($lines, $fileSha256, $progress, $scope, $waterbody): array {
            $this->db->statement("SET LOCAL postgis.gdal_enabled_drivers = 'GTiff'");
            $this->db->statement(<<<'SQL'
                CREATE TEMPORARY TABLE IF NOT EXISTS fishtactix_depth_grid_batch (
                    waterbody_id uuid NOT NULL, part integer NOT NULL, source_sha256 char(64) NOT NULL,
                    image_dates jsonb NOT NULL, sources jsonb NOT NULL, processing jsonb NOT NULL, rast raster NOT NULL
                ) ON COMMIT DROP
                SQL);
            $build = null;
            $count = 0;
            $reported = 0;
            $seen = [];
            $replaced = [];
            $batch = [];
            $batchBytes = 0;
            foreach ($lines as $number => $line) {
                if (trim($line) === '') {
                    continue;
                }
                $row = json_decode($line, true, 512, JSON_THROW_ON_ERROR);
                if (! is_array($row)) {
                    throw new InvalidArgumentException("Line {$number}: JSON object required.");
                }
                if ($build === null) {
                    $build = $this->build($row['dataset'] ?? null, $fileSha256);
                    if ($scope !== null && $build !== self::BUILD_PREFIX . '-tile-' . substr(hash('sha256', $waterbody . '/' . $scope->key), 0, 32)) {
                        throw new InvalidArgumentException('Unexpected public tile build ID.');
                    }
                    continue;
                }
                $tile = $this->tile($row, (int) $number);
                $key = $tile['source'] . ':' . $tile['source_id'] . ':' . $tile['part'];
                if (isset($seen[$key])) {
                    throw new InvalidArgumentException("Line {$number}: duplicate waterbody tile.");
                }
                $seen[$key] = true;
                if ($batch !== [] && $batchBytes + strlen($tile['geotiff']) > self::BATCH_BYTES) {
                    $this->flush($build, $batch, $replaced, $scope, $waterbody);
                    $batch = [];
                    $batchBytes = 0;
                }
                $batch[] = $tile;
                $batchBytes += strlen($tile['geotiff']);
                $count++;
                if (count($batch) >= 100) {
                    $this->flush($build, $batch, $replaced, $scope, $waterbody);
                    $batch = [];
                    $batchBytes = 0;
                }
                if ($progress !== null && $count - $reported >= 10000) {
                    $progress($count);
                    $reported = $count;
                }
            }
            if ($build === null || $count === 0) {
                throw new InvalidArgumentException('Build header and grid tiles required.');
            }
            if ($batch !== []) {
                $this->flush($build, $batch, $replaced, $scope, $waterbody);
            }
            $summary = $this->db->selectOne('SELECT count(*) AS tiles, count(DISTINCT waterbody_id) AS waterbodies FROM waterbody_depth_grids WHERE build_id = ?', [$build]);

            return [
                'build' => $build,
                'waterbodies' => $summary instanceof stdClass && is_numeric($summary->waterbodies) ? (int) $summary->waterbodies : 0,
                'tiles' => $summary instanceof stdClass && is_numeric($summary->tiles) ? (int) $summary->tiles : 0,
            ];
        });
    }

    private function build(mixed $header, string $fileSha256): string
    {
        if (! is_array($header) || ($header['kind'] ?? null) !== 'fused_depth_grid' || ($header['srid'] ?? null) !== 4326) {
            throw new InvalidArgumentException('Fused depth grid WGS84 header required.');
        }
        $id = $header['id'] ?? null;
        if (! is_string($id) || preg_match('/^' . preg_quote(self::BUILD_PREFIX, '/') . '(-[a-z0-9.-]{1,40})?$/D', $id) !== 1) {
            throw new InvalidArgumentException('Build id must start with ' . self::BUILD_PREFIX . '.');
        }
        $text = [];
        foreach (['algorithm_version' => 64, 'attribution' => 4000, 'licence' => 255] as $field => $limit) {
            $value = $header[$field] ?? null;
            if (! is_string($value) || trim($value) === '' || mb_strlen($value) > $limit) {
                throw new InvalidArgumentException("Build {$field} required.");
            }
            $text[$field] = $value;
        }
        foreach (['parameters_sha256', 'input_sha256'] as $field) {
            if (! is_string($header[$field] ?? null) || preg_match('/^[a-f0-9]{64}$/D', $header[$field]) !== 1) {
                throw new InvalidArgumentException("Build {$field} required.");
            }
        }
        $builtAt = $header['built_at'] ?? null;
        if (! is_string($builtAt) || strtotime($builtAt) === false) {
            throw new InvalidArgumentException('Build built_at required.');
        }
        $this->db->statement(
            'INSERT INTO depth_grid_builds (id, algorithm_version, parameters_sha256, input_sha256, file_sha256, attribution, licence, header, built_at, imported_at)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?::jsonb, ?, now())
             ON CONFLICT (id) DO UPDATE SET algorithm_version = EXCLUDED.algorithm_version, parameters_sha256 = EXCLUDED.parameters_sha256,
                input_sha256 = EXCLUDED.input_sha256, file_sha256 = EXCLUDED.file_sha256, attribution = EXCLUDED.attribution,
                licence = EXCLUDED.licence, header = EXCLUDED.header, built_at = EXCLUDED.built_at, imported_at = now()',
            [$id, $text['algorithm_version'], $header['parameters_sha256'], $header['input_sha256'], $fileSha256,
                $text['attribution'], $text['licence'], json_encode($header, JSON_THROW_ON_ERROR), $builtAt],
        );

        return $id;
    }

    /**
     * @param array<mixed> $row
     * @return array{source: string, source_id: string, part: int, geotiff: string, sha256: string, image_dates: string, sources: string, processing: string}
     */
    private function tile(array $row, int $number): array
    {
        $waterbody = $row['waterbody'] ?? null;
        $source = is_array($waterbody) ? ($waterbody['source'] ?? null) : null;
        $sourceId = is_array($waterbody) ? ($waterbody['source_id'] ?? null) : null;
        $part = $row['part'] ?? null;
        $encoded = $row['geotiff'] ?? null;
        $pin = $row['sha256'] ?? null;
        if (! in_array($source, self::SOURCES, true) || ! is_string($sourceId) || preg_match('/^[A-Za-z0-9:_.-]{1,64}$/D', $sourceId) !== 1
            || ! is_int($part) || $part < 0 || $part > 1_000_000 || ! is_string($encoded) || ! is_string($pin)) {
            throw new InvalidArgumentException("Line {$number}: waterbody source key, part and GeoTIFF required.");
        }
        $bytes = base64_decode($encoded, true);
        if ($bytes === false || ! hash_equals($pin, hash('sha256', $bytes))) {
            throw new InvalidArgumentException("Line {$number}: grid checksum mismatch.");
        }
        $dates = $row['image_dates'] ?? [];
        if (! is_array($dates) || array_filter($dates, static fn(mixed $d): bool => ! is_string($d) || preg_match('/^\d{4}-\d{2}-\d{2}$/D', $d) !== 1) !== []) {
            throw new InvalidArgumentException("Line {$number}: image dates must be YYYY-MM-DD.");
        }
        $sources = $row['sources'] ?? [];
        $processing = $row['processing'] ?? [];
        if (! is_array($sources) || ! is_array($processing)) {
            throw new InvalidArgumentException("Line {$number}: sources and processing must be objects.");
        }
        if (array_key_exists('relief_version', $processing) || array_key_exists('relief_features', $processing)) {
            if (($processing['relief_version'] ?? null) !== GridRelief::VERSION) {
                throw new InvalidArgumentException("Line {$number}: invalid grid relief version.");
            }
            $processing['relief_features'] = GridRelief::validate($processing['relief_features'] ?? null);
        }

        return [
            'source' => $source, 'source_id' => $sourceId, 'part' => $part, 'geotiff' => $encoded, 'sha256' => $pin,
            'image_dates' => json_encode(array_values($dates), JSON_THROW_ON_ERROR),
            'sources' => json_encode((object) $sources, JSON_THROW_ON_ERROR),
            'processing' => json_encode((object) $processing, JSON_THROW_ON_ERROR),
        ];
    }

    /**
     * @param list<array{source: string, source_id: string, part: int, geotiff: string, sha256: string, image_dates: string, sources: string, processing: string}> $tiles
     * @param array<string, true> $replaced waterbodies already cleared in this build run
     */
    private function flush(string $build, array $tiles, array &$replaced, ?DepthTileKey $scope, ?string $waterbody): void
    {
        $this->db->statement('TRUNCATE fishtactix_depth_grid_batch');
        $values = implode(',', array_fill(0, count($tiles), '(?,?,?,?,?,?,?,?)'));
        $bindings = [];
        foreach ($tiles as $t) {
            array_push($bindings, $t['source'], $t['source_id'], $t['part'], $t['geotiff'], $t['sha256'], $t['image_dates'], $t['sources'], $t['processing']);
        }
        $this->db->statement(<<<SQL
            WITH input(source, source_id, part, encoded, sha256, image_dates, sources, processing) AS (VALUES {$values})
            INSERT INTO fishtactix_depth_grid_batch (waterbody_id, part, source_sha256, image_dates, sources, processing, rast)
            SELECT w.id, i.part::integer, i.sha256, i.image_dates::jsonb, i.sources::jsonb, i.processing::jsonb,
                ST_FromGDALRaster(decode(i.encoded, 'base64'))
            FROM input i JOIN waterbodies w ON w.source = i.source AND w.source_id = i.source_id
            SQL, $bindings);
        $validation = $this->db->selectOne(<<<'SQL'
            WITH checked AS MATERIALIZED (
                SELECT b.*, CASE WHEN ST_NumBands(rast) = 4 THEN ST_SummaryStats(rast, 1, true) END AS lo,
                    CASE WHEN ST_NumBands(rast) = 4 THEN ST_SummaryStats(rast, 2, true) END AS hi,
                    CASE WHEN ST_NumBands(rast) = 4 THEN ST_SummaryStats(rast, 3, false) END AS quality,
                    CASE WHEN ST_NumBands(rast) = 4 THEN ST_SummaryStats(rast, 4, false) END AS provenance
                FROM fishtactix_depth_grid_batch b
            )
            SELECT count(*) AS records, bool_and(
                ST_SRID(rast) = 4326 AND ST_NumBands(rast) = 4 AND ST_Width(rast) <= 256 AND ST_Height(rast) <= 256
                AND ST_SkewX(rast) = 0 AND ST_SkewY(rast) = 0 AND ST_ScaleX(rast) > 0 AND ST_ScaleY(rast) < 0
                AND ST_ScaleX(rast) <= 0.01 AND abs(ST_ScaleY(rast)) <= 0.01
                AND ((lo).count = 0 OR (lo).min >= 0) AND ((hi).count = 0 OR (hi).min >= 0)
                AND (quality).min >= 0 AND (quality).max <= 100 AND (provenance).min >= 0 AND (provenance).max <= 6
                AND ST_Intersects(ST_ConvexHull(rast), w.geom)
            ) AS valid
            FROM checked b JOIN waterbodies w ON w.id = b.waterbody_id
            SQL);
        if (! $validation instanceof stdClass || ! is_numeric($validation->records)
            || (int) $validation->records !== count($tiles) || $validation->valid !== true) {
            throw new InvalidArgumentException('Unknown waterbody, invalid or misplaced depth grid tile in batch.');
        }
        if ($scope !== null) {
            $bounded = $this->db->selectOne(<<<'SQL'
                SELECT bool_and(waterbody_id = ? AND
                    ST_CoveredBy(ST_ConvexHull(rast), ST_Expand(ST_MakeEnvelope(?, ?, ?, ?, 4326),
                        abs(ST_ScaleX(rast)), abs(ST_ScaleY(rast))))) AS valid
                FROM fishtactix_depth_grid_batch
                SQL, [$waterbody, ...$scope->bounds()]);
            if (! $bounded instanceof stdClass || $bounded->valid !== true) {
                throw new InvalidArgumentException('Grid tile outside its requested public cell.');
            }
        }
        $new = [];
        foreach ($this->db->select('SELECT DISTINCT waterbody_id FROM fishtactix_depth_grid_batch') as $row) {
            if ($row instanceof stdClass && is_string($row->waterbody_id) && ! isset($replaced[$row->waterbody_id])) {
                $new[] = $row->waterbody_id;
                $replaced[$row->waterbody_id] = true;
            }
        }
        // A rebuilt waterbody replaces all its older tiles of any build, so stale tiles never mix.
        if ($new !== []) {
            $this->db->delete('DELETE FROM waterbody_depth_grids WHERE waterbody_id = ANY(?::uuid[]) AND tile_key IS NOT DISTINCT FROM ?::varchar', ['{' . implode(',', $new) . '}', $scope?->key]);
        }
        $this->db->statement(<<<'SQL'
            INSERT INTO waterbody_depth_grids (build_id, waterbody_id, part, source_sha256, image_dates, sources, processing, rast, imported_at, tile_key)
            SELECT ?, waterbody_id, part, source_sha256, image_dates, sources, processing, rast, now(), ? FROM fishtactix_depth_grid_batch
            SQL, [$build, $scope?->key]);
    }
}
