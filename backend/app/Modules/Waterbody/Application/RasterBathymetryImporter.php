<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use Closure;
use Illuminate\Database\ConnectionInterface;
use InvalidArgumentException;
use stdClass;

/** Original model rasters, exactly joined by HydroLAKES ID, never measured mode A zones. */
final readonly class RasterBathymetryImporter
{
    public function __construct(private ConnectionInterface $db) {}

    /**
     * @param iterable<int, string> $lines
     * @param (Closure(int): void)|null $progress
     * @return array{dataset: string, waterbodies: int, tiles: int}
     */
    public function import(iterable $lines, string $fileSha256, ?Closure $progress = null, bool $append = false): array
    {
        return $this->db->transaction(function () use ($lines, $fileSha256, $progress, $append): array {
            $this->db->statement("SET LOCAL postgis.gdal_enabled_drivers = 'GTiff'");
            $this->db->statement(<<<'SQL'
                CREATE TEMPORARY TABLE IF NOT EXISTS fishtactix_bathymetry_raster_batch (
                    source_id varchar(64), part bigint, source_sha256 char(64), processing jsonb,
                    rast raster NOT NULL, waterbody_id uuid NOT NULL
                ) ON COMMIT DROP
                SQL);
            $runId = bin2hex(random_bytes(16));
            $dataset = null;
            $count = 0;
            $reported = 0;
            $seen = [];
            $batch = [];
            $batchBytes = 0;
            foreach ($lines as $number => $line) {
                if (trim($line) === '') {
                    continue;
                }
                $row = json_decode($line, true, 512, JSON_THROW_ON_ERROR);
                if (! is_array($row)) {
                    throw new InvalidArgumentException('JSON object required.');
                }
                if ($dataset === null) {
                    $dataset = $this->dataset($row['dataset'] ?? null, $fileSha256, $append);
                    continue;
                }
                $id = $row['source_id'] ?? null;
                $encoded = $row['geotiff'] ?? null;
                $pin = $row['sha256'] ?? null;
                $part = $row['part'] ?? 0;
                $key = is_string($id) && is_int($part) ? $id . ':' . $part : '';
                if (! is_string($id) || preg_match('/^[1-9][0-9]{0,15}$/D', $id) !== 1 || ! is_int($part) || $part < 0 || $part > 10000000 || isset($seen[$key])
                    || ! is_string($encoded) || ! is_string($pin)) {
                    throw new InvalidArgumentException("Line {$number}: unique HydroLAKES id and GeoTIFF required.");
                }
                $bytes = base64_decode($encoded, true);
                if ($bytes === false || ! hash_equals($pin, hash('sha256', $bytes))) {
                    throw new InvalidArgumentException("Line {$number}: raster checksum mismatch.");
                }
                unset($bytes);
                $seen[$key] = true;
                if ($batch !== [] && $batchBytes + strlen($encoded) > 4 * 1024 * 1024) {
                    $this->flush($dataset, $batch, $fileSha256, $runId);
                    $batch = [];
                    $batchBytes = 0;
                }
                $batch[] = [$id, $part, $encoded, $pin, json_encode($row['processing'] ?? ['resampling' => 'none'], JSON_THROW_ON_ERROR)];
                $batchBytes += strlen($encoded);
                $count++;
                if (count($batch) >= 100 || $batchBytes >= 4 * 1024 * 1024) {
                    $this->flush($dataset, $batch, $fileSha256, $runId);
                    $batch = [];
                    $batchBytes = 0;
                    if ($count - $reported >= 10000 && $progress !== null) {
                        $progress($count);
                        $reported = $count;
                    }
                }
            }
            if ($dataset === null || $count === 0) {
                throw new InvalidArgumentException('Dataset header and rasters required.');
            }
            if ($batch !== []) {
                $this->flush($dataset, $batch, $fileSha256, $runId);
            }
            $summary = $this->db->selectOne('SELECT count(*) AS tiles, count(DISTINCT waterbody_id) AS waterbodies FROM waterbody_bathymetry_rasters WHERE dataset_id = ?', [$dataset]);

            $this->db->statement(
                'INSERT INTO bathymetry_raster_imports (dataset_id, file_sha256, input_sha256, append_mode,
                    input_records, result_waterbodies, result_tiles, run_id, imported_at)
                 SELECT id, ?, input_sha256, ?, ?, ?, ?, ?, now() FROM bathymetry_datasets WHERE id = ?
                 ON CONFLICT (dataset_id, file_sha256) DO UPDATE SET append_mode = EXCLUDED.append_mode,
                    input_records = EXCLUDED.input_records, result_waterbodies = EXCLUDED.result_waterbodies,
                    result_tiles = EXCLUDED.result_tiles, run_id = EXCLUDED.run_id, imported_at = now()',
                [$fileSha256, $append, $count,
                    $summary instanceof stdClass && is_numeric($summary->waterbodies) ? (int) $summary->waterbodies : 0,
                    $summary instanceof stdClass && is_numeric($summary->tiles) ? (int) $summary->tiles : 0, $runId, $dataset],
            );
            return [
                'dataset' => $dataset,
                'waterbodies' => $summary instanceof stdClass && is_numeric($summary->waterbodies) ? (int) $summary->waterbodies : 0,
                'tiles' => $summary instanceof stdClass && is_numeric($summary->tiles) ? (int) $summary->tiles : 0,
            ];
        });
    }

    private function dataset(mixed $header, string $fileSha256, bool $append): string
    {
        if (! is_array($header) || ($header['id'] ?? null) !== 'globathy-v1'
            || ($header['mode'] ?? null) !== 'C' || ($header['kind'] ?? null) !== 'modelled_bathymetry_raster'
            || ($header['srid'] ?? null) !== 4326 || ($header['licence'] ?? null) !== 'CC0 1.0') {
            throw new InvalidArgumentException('CC0 GLOBathy WGS84 model dataset required.');
        }
        $fields = [];
        foreach (['provider' => 255, 'title' => 255, 'attribution' => 255, 'quality' => 32, 'vertical_reference' => 255] as $field => $limit) {
            $value = $header[$field] ?? null;
            if (! is_string($value) || trim($value) === '' || mb_strlen($value) > $limit) {
                throw new InvalidArgumentException("Dataset {$field} required.");
            }
            $fields[$field] = $value;
        }
        $input = $header['input_sha256'] ?? null;
        if (! is_string($input) || preg_match('/^[a-f0-9]{64}$/D', $input) !== 1
            || preg_match('/^[a-f0-9]{64}$/D', $fileSha256) !== 1) {
            throw new InvalidArgumentException('Dataset checksums required.');
        }
        $existing = $this->db->selectOne("SELECT * FROM bathymetry_datasets WHERE id = 'globathy-v1' FOR UPDATE");
        if ($append && (! $existing instanceof stdClass || $existing->input_sha256 !== $input
            || $existing->kind !== 'modelled_bathymetry_raster' || $existing->mode !== 'C' || $existing->licence !== 'CC0 1.0')) {
            throw new InvalidArgumentException('Append requires an existing GLOBathy dataset from the same source archive.');
        }
        $this->db->statement(
            "INSERT INTO bathymetry_datasets (id, provider, title, kind, mode, licence, attribution, source_srid,
                quality, vertical_reference, input_sha256, file_sha256, imported_at)
             VALUES ('globathy-v1', ?, ?, 'modelled_bathymetry_raster', 'C', 'CC0 1.0', ?, 4326, ?, ?, ?, ?, now())
             ON CONFLICT (id) DO UPDATE SET provider = EXCLUDED.provider, title = EXCLUDED.title,
                attribution = EXCLUDED.attribution, quality = EXCLUDED.quality, vertical_reference = EXCLUDED.vertical_reference,
                input_sha256 = EXCLUDED.input_sha256, file_sha256 = EXCLUDED.file_sha256, imported_at = now()",
            [$fields['provider'], $fields['title'], $fields['attribution'], $fields['quality'], $fields['vertical_reference'], $input, $fileSha256],
        );
        if (! $append) {
            $this->db->delete("DELETE FROM waterbody_bathymetry_rasters WHERE dataset_id = 'globathy-v1'");
            $this->db->delete("DELETE FROM bathymetry_raster_imports WHERE dataset_id = 'globathy-v1'");
        }

        return 'globathy-v1';
    }

    /** @param list<array{string, int, string, string, string}> $rows */
    private function flush(string $dataset, array $rows, string $fileSha256, string $runId): void
    {
        $this->db->statement('TRUNCATE fishtactix_bathymetry_raster_batch');
        $values = implode(',', array_fill(0, count($rows), '(?,?,?,?,?)'));
        $bindings = [];
        foreach ($rows as $row) {
            array_push($bindings, ...$row);
        }
        // Decode each GeoTIFF once. Keep the batch in a private temporary table, not in
        // PHP or repeated SQL expressions; large batches can use PostgreSQL's temp storage.
        $this->db->statement(<<<SQL
            WITH input(source_id, part, encoded, sha256, processing) AS (VALUES {$values})
            INSERT INTO fishtactix_bathymetry_raster_batch (source_id, part, source_sha256, processing, rast, waterbody_id)
            SELECT i.source_id, i.part::bigint, i.sha256, i.processing::jsonb,
                ST_FromGDALRaster(decode(i.encoded, 'base64')), w.id
            FROM input i JOIN waterbodies w ON w.source = 'hydrolakes-v10' AND w.source_id = i.source_id
            SQL, $bindings);
        $validation = $this->db->selectOne(<<<'SQL'
            WITH checked AS MATERIALIZED (
                SELECT b.*, CASE WHEN ST_NumBands(rast) = 1 THEN ST_SummaryStats(rast, 1, true) ELSE NULL END AS summary
                FROM fishtactix_bathymetry_raster_batch b
            )
            SELECT count(*) AS records, bool_and(CASE
                WHEN ST_SRID(rast) <> 4326 OR ST_NumBands(rast) <> 1 THEN false
                ELSE ST_ScaleX(rast) >= 1.0 / 3600 - 1e-12 AND ST_ScaleX(rast) < 'Infinity'::float8
                    AND ST_ScaleY(rast) <= -1.0 / 3600 + 1e-12 AND ST_ScaleY(rast) > '-Infinity'::float8
                    AND ST_SkewX(rast) = 0 AND ST_SkewY(rast) = 0
                    AND (summary).min IS NOT NULL AND (summary).min >= 0 AND (summary).max < 'Infinity'::float8
                    AND ST_Intersects(ST_ConvexHull(rast), w.geom) END) AS valid
            FROM checked b JOIN waterbodies w ON w.id = b.waterbody_id
            SQL);
        if (! $validation instanceof stdClass || ! is_numeric($validation->records)
            || (int) $validation->records !== count($rows) || $validation->valid !== true) {
            throw new InvalidArgumentException('Unknown, invalid or misplaced GLOBathy raster in batch.');
        }
        // Re-importing a regional file replaces only those lakes, including all older tiles.
        $this->db->delete(<<<'SQL'
            DELETE FROM waterbody_bathymetry_rasters r USING fishtactix_bathymetry_raster_batch b
            WHERE r.dataset_id = ? AND r.waterbody_id = b.waterbody_id AND r.source_id = b.source_id
                AND (r.processing->>'import_run_id') IS DISTINCT FROM ?
            SQL, [$dataset, $runId]);
        $this->db->statement(<<<'SQL'
            INSERT INTO waterbody_bathymetry_rasters (dataset_id, waterbody_id, source_id, tile_number, source_sha256, processing, rast)
            SELECT ?, b.waterbody_id, b.source_id, b.part * 1000000 + t.ordinality,
                b.source_sha256, b.processing || jsonb_build_object('import_file_sha256', ?::text, 'import_run_id', ?::text), t.rast
            FROM fishtactix_bathymetry_raster_batch b
                CROSS JOIN LATERAL ST_Tile(b.rast, 256, 256, false) WITH ORDINALITY AS t(rast, ordinality)
            WHERE ST_Count(t.rast, 1, true) > 0
            SQL, [$dataset, $fileSha256, $runId]);
    }
}
