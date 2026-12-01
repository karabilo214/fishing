<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use App\Modules\Waterbody\Domain\WaterbodyId;
use Illuminate\Database\ConnectionInterface;
use InvalidArgumentException;
use JsonException;

/**
 * Imports newline-delimited GeoJSON features prepared by `tools/geodata` (e.g. HydroLAKES).
 *
 * Idempotent: rows are upserted by (source, source_id) with a deterministic UUID. Geometries
 * are made valid and stored as MultiPolygon; values keep their source status (reported or
 * modelled). Nothing missing is filled in.
 */
final readonly class WaterbodyImporter
{
    private const array KINDS = ['lake', 'reservoir', 'regulated_lake', 'river'];

    private const array STATUSES = ['reported', 'modelled'];

    public function __construct(private ConnectionInterface $db) {}

    /**
     * @param iterable<int, string> $lines
     * @return array{imported: int}
     */
    public function import(iterable $lines, int $batchSize = 500): array
    {
        $batch = [];
        $imported = 0;
        foreach ($lines as $number => $line) {
            if (trim($line) === '') {
                continue;
            }
            $batch[] = $this->row($line, $number + 1);
            if (count($batch) >= $batchSize) {
                $imported += $this->flush($batch);
                $batch = [];
            }
        }
        if ($batch !== []) {
            $imported += $this->flush($batch);
        }

        return ['imported' => $imported];
    }

    /** @return list<string|float|null> */
    private function row(string $line, int $number): array
    {
        try {
            $feature = json_decode($line, true, 512, JSON_THROW_ON_ERROR);
        } catch (JsonException $error) {
            throw new InvalidArgumentException("Line {$number}: invalid JSON.", 0, $error);
        }
        if (! is_array($feature) || ! is_array($feature['properties'] ?? null) || ! is_array($feature['geometry'] ?? null)) {
            throw new InvalidArgumentException("Line {$number}: GeoJSON feature required.");
        }
        if (! in_array($feature['geometry']['type'] ?? null, ['Polygon', 'MultiPolygon'], true)) {
            throw new InvalidArgumentException("Line {$number}: mapped water polygon required.");
        }
        /** @var array<string, mixed> $p */
        $p = $feature['properties'];
        $source = $p['source'] ?? null;
        $sourceId = $p['source_id'] ?? null;
        $kind = $p['kind'] ?? null;
        $area = $p['area_m2'] ?? null;
        if (! is_string($source) || $source === '' || ! is_string($sourceId) || $sourceId === '' || ! in_array($kind, self::KINDS, true) || ! is_numeric($area) || (float) $area <= 0) {
            throw new InvalidArgumentException("Line {$number}: source, kind and positive area required.");
        }
        foreach (['depth_avg' => 'depth_avg_m', 'volume' => 'volume_m3'] as $prefix => $field) {
            $status = $p[$prefix . '_status'] ?? null;
            if (($p[$field] ?? null) === null ? $status !== null : ! in_array($status, self::STATUSES, true)) {
                throw new InvalidArgumentException("Line {$number}: {$field} needs a matching status.");
            }
        }
        $country = $p['country_code'] ?? null;
        if ($country !== null && (! is_string($country) || preg_match('/^[A-Z]{2}$/D', $country) !== 1)) {
            throw new InvalidArgumentException("Line {$number}: ISO country code expected.");
        }

        return [
            WaterbodyId::for($source, $sourceId), $source, $sourceId,
            self::text($p['name'] ?? null, 255), $country, self::text($p['country_name'] ?? null, 64), $kind,
            (float) $area, self::number($p['shore_length_m'] ?? null), self::number($p['volume_m3'] ?? null),
            self::text($p['volume_status'] ?? null, 16), self::number($p['depth_avg_m'] ?? null), self::text($p['depth_avg_status'] ?? null, 16),
            self::number($p['elevation_m'] ?? null), json_encode($feature['geometry'], JSON_THROW_ON_ERROR),
        ];
    }

    /** @param list<list<string|float|null>> $rows */
    private function flush(array $rows): int
    {
        $values = implode(',', array_fill(0, count($rows), '(?,?,?,?,?,?,?,?,?,?,?,?,?,?, ST_Multi(ST_CollectionExtract(ST_MakeValid(ST_SetSRID(ST_GeomFromGeoJSON(?), 4326)), 3)))'));
        $this->db->statement(<<<SQL
            INSERT INTO waterbodies (id, source, source_id, name, country_code, country_name, kind, area_m2,
                shore_length_m, volume_m3, volume_status, depth_avg_m, depth_avg_status, elevation_m, geom, centroid,
                created_at, updated_at)
            SELECT v.id::uuid, v.source, v.source_id, v.name, v.country_code, v.country_name, v.kind, v.area_m2::double precision,
                v.shore_length_m::double precision, v.volume_m3::double precision, v.volume_status, v.depth_avg_m::double precision,
                v.depth_avg_status, v.elevation_m::double precision, v.geom, ST_PointOnSurface(v.geom), now(), now()
            FROM (VALUES {$values}) AS v(id, source, source_id, name, country_code, country_name, kind, area_m2,
                shore_length_m, volume_m3, volume_status, depth_avg_m, depth_avg_status, elevation_m, geom)
            ON CONFLICT (source, source_id) DO UPDATE SET name = EXCLUDED.name, country_code = EXCLUDED.country_code,
                country_name = EXCLUDED.country_name, kind = EXCLUDED.kind, area_m2 = EXCLUDED.area_m2,
                shore_length_m = EXCLUDED.shore_length_m, volume_m3 = EXCLUDED.volume_m3, volume_status = EXCLUDED.volume_status,
                depth_avg_m = EXCLUDED.depth_avg_m, depth_avg_status = EXCLUDED.depth_avg_status, elevation_m = EXCLUDED.elevation_m,
                geom = EXCLUDED.geom, centroid = EXCLUDED.centroid, updated_at = now()
            SQL, array_merge(...$rows));

        return count($rows);
    }

    private static function text(mixed $value, int $max): ?string
    {
        return is_string($value) && trim($value) !== '' ? mb_substr(trim($value), 0, $max) : null;
    }

    private static function number(mixed $value): ?float
    {
        return is_int($value) || is_float($value) ? (is_finite((float) $value) ? (float) $value : null) : null;
    }
}
