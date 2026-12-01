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
    public function import(iterable $lines, string $fileSha256, ?Closure $progress = null): array
    {
        return $this->db->transaction(function () use ($lines, $fileSha256, $progress): array {
            // Enable only the driver required for this import, only within the transaction.
            $this->db->statement("SET LOCAL postgis.gdal_enabled_drivers = 'GTiff'");
            $dataset = null;
            $count = 0;
            $seen = [];
            foreach ($lines as $number => $line) {
                if (trim($line) === '') {
                    continue;
                }
                $row = json_decode($line, true, 512, JSON_THROW_ON_ERROR);
                if (! is_array($row)) {
                    throw new InvalidArgumentException('JSON object required.');
                }
                if ($dataset === null) {
                    $dataset = $this->dataset($row['dataset'] ?? null, $fileSha256);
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
                $seen[$key] = true;
                $this->store($dataset, $id, $encoded, $pin, $part, json_encode($row['processing'] ?? ['resampling' => 'none'], JSON_THROW_ON_ERROR));
                $count++;
                if ($count % 10000 === 0 && $progress !== null) {
                    $progress($count);
                }
            }
            if ($dataset === null || $count === 0) {
                throw new InvalidArgumentException('Dataset header and rasters required.');
            }
            $summary = $this->db->selectOne('SELECT count(*) AS tiles, count(DISTINCT waterbody_id) AS waterbodies FROM waterbody_bathymetry_rasters WHERE dataset_id = ?', [$dataset]);

            return [
                'dataset' => $dataset,
                'waterbodies' => $summary instanceof stdClass && is_numeric($summary->waterbodies) ? (int) $summary->waterbodies : 0,
                'tiles' => $summary instanceof stdClass && is_numeric($summary->tiles) ? (int) $summary->tiles : 0,
            ];
        });
    }

    private function dataset(mixed $header, string $fileSha256): string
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
        $this->db->statement(
            "INSERT INTO bathymetry_datasets (id, provider, title, kind, mode, licence, attribution, source_srid,
                quality, vertical_reference, input_sha256, file_sha256, imported_at)
             VALUES ('globathy-v1', ?, ?, 'modelled_bathymetry_raster', 'C', 'CC0 1.0', ?, 4326, ?, ?, ?, ?, now())
             ON CONFLICT (id) DO UPDATE SET provider = EXCLUDED.provider, title = EXCLUDED.title,
                attribution = EXCLUDED.attribution, quality = EXCLUDED.quality, vertical_reference = EXCLUDED.vertical_reference,
                input_sha256 = EXCLUDED.input_sha256, file_sha256 = EXCLUDED.file_sha256, imported_at = now()",
            [$fields['provider'], $fields['title'], $fields['attribution'], $fields['quality'], $fields['vertical_reference'], $input, $fileSha256],
        );
        $this->db->delete("DELETE FROM waterbody_bathymetry_rasters WHERE dataset_id = 'globathy-v1'");

        return 'globathy-v1';
    }

    private static function number(mixed $value): float
    {
        if (! is_numeric($value) || ! is_finite((float) $value)) {
            throw new InvalidArgumentException('Finite raster metadata required.');
        }

        return (float) $value;
    }

    private function store(string $dataset, string $sourceId, string $encoded, string $pin, int $part, string $processing): void
    {
        $lake = $this->db->selectOne("SELECT id FROM waterbodies WHERE source = 'hydrolakes-v10' AND source_id = ?", [$sourceId]);
        if (! $lake instanceof stdClass || ! is_string($lake->id)) {
            throw new InvalidArgumentException("Unknown HydroLAKES lake {$sourceId}.");
        }
        $metadata = $this->db->selectOne(<<<'SQL'
            WITH r AS MATERIALIZED (SELECT ST_FromGDALRaster(decode(?, 'base64')) AS rast),
                stats AS MATERIALIZED (SELECT rast, ST_SummaryStats(rast, 1, true) AS summary FROM r)
            SELECT ST_SRID(rast) AS srid, ST_NumBands(rast) AS bands, ST_ScaleX(rast) AS dx, ST_ScaleY(rast) AS dy,
                ST_SkewX(rast) AS skew_x, ST_SkewY(rast) AS skew_y,
                (summary).min AS minimum,
                (summary).max AS maximum,
                ST_Intersects(ST_ConvexHull(rast), w.geom) AS overlaps
            FROM stats CROSS JOIN waterbodies w WHERE w.id = ?
            SQL, [$encoded, $lake->id]);
        if (! $metadata instanceof stdClass || self::number($metadata->srid) !== 4326.0 || self::number($metadata->bands) !== 1.0
            || self::number($metadata->dx) < 1 / 3600 - 1e-12 || self::number($metadata->dy) > -1 / 3600 + 1e-12
            || self::number($metadata->skew_x) !== 0.0 || self::number($metadata->skew_y) !== 0.0
            || $metadata->minimum === null || ! is_numeric($metadata->minimum) || (float) $metadata->minimum < 0
            || ! is_finite(self::number($metadata->maximum)) || ! $metadata->overlaps) {
            throw new InvalidArgumentException("Invalid or misplaced GLOBathy raster {$sourceId}.");
        }
        $this->db->statement(<<<'SQL'
            INSERT INTO waterbody_bathymetry_rasters (dataset_id, waterbody_id, source_id, tile_number, source_sha256, processing, rast)
            SELECT ?, ?::uuid, ?, (?::bigint * 1000000 + t.ordinality), ?, ?::jsonb, t.rast
            FROM ST_Tile(ST_FromGDALRaster(decode(?, 'base64')), 256, 256, false) WITH ORDINALITY AS t(rast, ordinality)
            WHERE ST_Count(t.rast, 1, true) > 0
            SQL, [$dataset, $lake->id, $sourceId, $part, $pin, $processing, $encoded]);
    }
}
