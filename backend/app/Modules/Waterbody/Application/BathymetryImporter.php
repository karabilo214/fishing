<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use App\Modules\Waterbody\Domain\DepthMode;
use Illuminate\Database\ConnectionInterface;
use InvalidArgumentException;
use JsonException;
use stdClass;

/**
 * Imports measured depth zones prepared by `tools/geodata` (e.g. `syke_depths.py`).
 *
 * The first line describes the dataset; the rest are zones with a depth class range. A
 * re-import replaces the dataset's zones in one transaction. Zones are linked to waterbodies
 * spatially, then every zone of one source lake follows the waterbody most of its zones fall
 * in. Zones outside any known waterbody stay unlinked rather than being attached by guess.
 */
final readonly class BathymetryImporter
{
    /** Source coordinate systems the importer accepts (WGS 84, ETRS-TM35FIN). */
    private const array SRIDS = [4326, 3067];

    /**
     * Simplification of the dissolved overview layer, degrees (about 5–10 m, like waterbody
     * outlines). Detailed map layers are built from the raw zones (roadmap 2.4.2).
     */
    private const float LAYER_TOLERANCE = 0.0001;

    /**
     * Share of a waterbody's measured area one lake name must cover to name it. Below that the
     * outline source has merged several surveyed lakes, and no single name is right.
     */
    private const float NAME_MIN_SHARE = 0.9;

    public function __construct(private ConnectionInterface $db) {}

    /**
     * @param iterable<int, string> $lines
     * @return array{dataset: string, zones: int, linked_zones: int, waterbodies: int}
     */
    public function import(iterable $lines, string $fileSha256, int $batchSize = 200): array
    {
        return $this->db->transaction(function () use ($lines, $fileSha256, $batchSize): array {
            $dataset = null;
            $batch = [];
            $zones = 0;
            foreach ($lines as $number => $line) {
                if (trim($line) === '') {
                    continue;
                }
                $decoded = self::decode($line, $number + 1);
                if ($dataset === null) {
                    $dataset = $this->dataset($decoded, $fileSha256);
                    continue;
                }
                $batch[] = $this->zone($decoded, $number + 1);
                if (count($batch) >= $batchSize) {
                    $zones += $this->flush($dataset, $batch);
                    $batch = [];
                }
            }
            if ($dataset === null) {
                throw new InvalidArgumentException('Dataset header required.');
            }
            if ($batch !== []) {
                $zones += $this->flush($dataset, $batch);
            }
            if ($zones === 0) {
                throw new InvalidArgumentException('No depth zones in the file.');
            }
            $this->link($dataset['id']);
            $this->rebuildLayers($dataset['id']);
            $this->rebuildNames($dataset['id']);

            $linked = $this->db->selectOne(
                'SELECT count(*) AS zones, count(DISTINCT waterbody_id) AS waterbodies FROM waterbody_depth_zones
                 WHERE dataset_id = ? AND waterbody_id IS NOT NULL',
                [$dataset['id']],
            );

            return [
                'dataset' => $dataset['id'],
                'zones' => $zones,
                'linked_zones' => $linked instanceof stdClass && is_numeric($linked->zones) ? (int) $linked->zones : 0,
                'waterbodies' => $linked instanceof stdClass && is_numeric($linked->waterbodies) ? (int) $linked->waterbodies : 0,
            ];
        });
    }

    /** @return array<string, mixed> */
    private static function decode(string $line, int $number): array
    {
        try {
            $decoded = json_decode($line, true, 512, JSON_THROW_ON_ERROR);
        } catch (JsonException $error) {
            throw new InvalidArgumentException("Line {$number}: invalid JSON.", 0, $error);
        }
        if (! is_array($decoded)) {
            throw new InvalidArgumentException("Line {$number}: JSON object required.");
        }

        /** @var array<string, mixed> $decoded */
        return $decoded;
    }

    /**
     * @param array<string, mixed> $header
     * @return array{id: string, srid: int}
     */
    private function dataset(array $header, string $fileSha256): array
    {
        $d = $header['dataset'] ?? null;
        if (! is_array($d)) {
            throw new InvalidArgumentException('Line 1: dataset header required.');
        }
        $id = $d['id'] ?? null;
        $srid = $d['srid'] ?? null;
        $mode = DepthMode::tryFrom(is_string($d['mode'] ?? null) ? $d['mode'] : '');
        $date = $d['data_date'] ?? null;
        if (! is_string($id) || preg_match('/^[a-z0-9][a-z0-9-]{1,63}$/D', $id) !== 1) {
            throw new InvalidArgumentException('Dataset id required.');
        }
        if (! in_array($srid, self::SRIDS, true)) {
            throw new InvalidArgumentException('Unsupported source coordinate system.');
        }
        // Only measured depth zones are imported here; estimates never enter mode A layers.
        if ($mode !== DepthMode::Detailed || ($d['kind'] ?? null) !== 'measured_depth_zones') {
            throw new InvalidArgumentException('Measured depth zones (mode A) required.');
        }
        if ($date !== null && (! is_string($date) || preg_match('/^\d{4}-\d{2}-\d{2}$/D', $date) !== 1)) {
            throw new InvalidArgumentException('Dataset date must be YYYY-MM-DD.');
        }
        $input = $d['input_sha256'] ?? null;
        if (! is_string($input) || preg_match('/^[a-f0-9]{64}$/D', $input) !== 1) {
            throw new InvalidArgumentException('Dataset input checksum required.');
        }
        $fields = [];
        foreach (['provider' => 255, 'title' => 255, 'licence' => 64, 'attribution' => 255, 'quality' => 32, 'vertical_reference' => 255] as $field => $max) {
            $value = $d[$field] ?? null;
            if (! is_string($value) || trim($value) === '' || mb_strlen($value) > $max) {
                throw new InvalidArgumentException("Dataset {$field} required.");
            }
            $fields[$field] = trim($value);
        }
        $scale = $d['scale'] ?? null;

        $this->db->statement(
            'INSERT INTO bathymetry_datasets (id, provider, title, kind, mode, licence, attribution, source_srid, data_date, scale,
                quality, vertical_reference, input_sha256, file_sha256, imported_at)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?::date, ?, ?, ?, ?, ?, now())
             ON CONFLICT (id) DO UPDATE SET provider = EXCLUDED.provider, title = EXCLUDED.title, kind = EXCLUDED.kind,
                mode = EXCLUDED.mode, licence = EXCLUDED.licence, attribution = EXCLUDED.attribution,
                source_srid = EXCLUDED.source_srid, data_date = EXCLUDED.data_date, scale = EXCLUDED.scale,
                quality = EXCLUDED.quality, vertical_reference = EXCLUDED.vertical_reference,
                input_sha256 = EXCLUDED.input_sha256, file_sha256 = EXCLUDED.file_sha256, imported_at = now()',
            [$id, $fields['provider'], $fields['title'], 'measured_depth_zones', $mode->value, $fields['licence'], $fields['attribution'],
                $srid, $date, is_string($scale) ? mb_substr($scale, 0, 32) : null, $fields['quality'], $fields['vertical_reference'],
                $input, $fileSha256],
        );
        $this->db->delete('DELETE FROM waterbody_depth_zones WHERE dataset_id = ?', [$id]);

        return ['id' => $id, 'srid' => $srid];
    }

    /**
     * @param array<string, mixed> $feature
     * @return list<string|float|null>
     */
    private function zone(array $feature, int $number): array
    {
        $p = $feature['properties'] ?? null;
        $geometry = $feature['geometry'] ?? null;
        if (($feature['type'] ?? null) !== 'Feature' || ! is_array($p) || ! is_array($geometry)
            || ! in_array($geometry['type'] ?? null, ['Polygon', 'MultiPolygon'], true)) {
            throw new InvalidArgumentException("Line {$number}: polygon feature required.");
        }
        $sourceId = $p['source_id'] ?? null;
        $min = $p['depth_min_m'] ?? null;
        $max = $p['depth_max_m'] ?? null;
        if (! is_string($sourceId) || $sourceId === '' || mb_strlen($sourceId) > 64) {
            throw new InvalidArgumentException("Line {$number}: source id required.");
        }
        if (! (is_int($min) || is_float($min)) || ! (is_int($max) || is_float($max)) || $min < 0 || $max <= $min) {
            throw new InvalidArgumentException("Line {$number}: depth range required.");
        }

        return [
            $sourceId, self::text($p['lake_ref'] ?? null, 32), self::text($p['survey_ref'] ?? null, 32),
            self::text($p['lake_name'] ?? null, 100), (float) $min, (float) $max, json_encode($geometry, JSON_THROW_ON_ERROR),
        ];
    }

    /**
     * @param array{id: string, srid: int} $dataset
     * @param list<list<string|float|null>> $rows
     */
    private function flush(array $dataset, array $rows): int
    {
        $values = implode(',', array_fill(0, count($rows), '(?,?,?,?,?,?,?)'));
        $params = [$dataset['id'], $dataset['srid']];
        foreach ($rows as $row) {
            array_push($params, ...$row);
        }
        $this->db->statement(<<<SQL
            WITH params AS (SELECT ?::varchar AS dataset_id, ?::integer AS srid)
            INSERT INTO waterbody_depth_zones (dataset_id, source_id, lake_ref, survey_ref, lake_name, depth_min_m, depth_max_m, geom)
            SELECT p.dataset_id, v.source_id, v.lake_ref, v.survey_ref, v.lake_name, v.depth_min_m::double precision, v.depth_max_m::double precision,
                ST_Multi(ST_CollectionExtract(ST_MakeValid(ST_Transform(ST_SetSRID(ST_GeomFromGeoJSON(v.geom), p.srid), 4326)), 3))
            FROM params p, (VALUES {$values}) AS v(source_id, lake_ref, survey_ref, lake_name, depth_min_m, depth_max_m, geom)
            SQL, $params);

        return count($rows);
    }

    private function link(string $dataset): void
    {
        $this->db->update(
            'UPDATE waterbody_depth_zones z SET waterbody_id = m.waterbody_id
             FROM (
                SELECT z2.id, (
                    SELECT w.id FROM waterbodies w
                    WHERE ST_Intersects(w.geom, ST_PointOnSurface(z2.geom))
                    ORDER BY w.area_m2, w.id LIMIT 1
                ) AS waterbody_id
                FROM waterbody_depth_zones z2 WHERE z2.dataset_id = ?
             ) m
             WHERE z.id = m.id',
            [$dataset],
        );
        // Shoreline generalisation leaves near-shore zones outside the outline: the lake's
        // other zones decide.
        $this->db->update(
            'WITH votes AS (
                SELECT lake_ref, waterbody_id, count(*) AS n FROM waterbody_depth_zones
                WHERE dataset_id = ? AND lake_ref IS NOT NULL AND waterbody_id IS NOT NULL
                GROUP BY lake_ref, waterbody_id
             ), best AS (
                SELECT DISTINCT ON (lake_ref) lake_ref, waterbody_id FROM votes ORDER BY lake_ref, n DESC, waterbody_id
             )
             UPDATE waterbody_depth_zones z SET waterbody_id = best.waterbody_id
             FROM best WHERE z.dataset_id = ? AND z.lake_ref = best.lake_ref',
            [$dataset, $dataset],
        );
    }

    private function rebuildLayers(string $dataset): void
    {
        $this->db->delete('DELETE FROM waterbody_depth_layers WHERE dataset_id = ?', [$dataset]);
        $this->db->statement(
            'INSERT INTO waterbody_depth_layers (waterbody_id, dataset_id, depth_min_m, depth_max_m, geom)
             SELECT waterbody_id, dataset_id, depth_min_m, depth_max_m, geom FROM (
                SELECT waterbody_id, dataset_id, depth_min_m, depth_max_m,
                    ST_Multi(ST_CollectionExtract(ST_MakeValid(ST_SimplifyPreserveTopology(ST_Union(geom), ?)), 3)) AS geom
                FROM waterbody_depth_zones WHERE dataset_id = ? AND waterbody_id IS NOT NULL
                GROUP BY waterbody_id, dataset_id, depth_min_m, depth_max_m
             ) dissolved
             WHERE NOT ST_IsEmpty(geom)',
            [self::LAYER_TOLERANCE, $dataset],
        );
    }

    private function rebuildNames(string $dataset): void
    {
        $this->db->delete('DELETE FROM waterbody_names WHERE dataset_id = ?', [$dataset]);
        // Only lake surveys name a waterbody; unnamed zones count against the share.
        $this->db->statement(
            'WITH areas AS (
                SELECT waterbody_id, lake_name, sum(ST_Area(geom::geography)) AS area FROM waterbody_depth_zones
                WHERE dataset_id = ? AND waterbody_id IS NOT NULL AND lake_ref IS NOT NULL
                GROUP BY waterbody_id, lake_name
             ), totals AS (
                SELECT waterbody_id, sum(area) AS total FROM areas GROUP BY waterbody_id
             )
             INSERT INTO waterbody_names (waterbody_id, dataset_id, name)
             SELECT a.waterbody_id, ?, a.lake_name FROM areas a JOIN totals t USING (waterbody_id)
             WHERE a.lake_name IS NOT NULL AND t.total > 0 AND a.area / t.total >= ?',
            [$dataset, $dataset, self::NAME_MIN_SHARE],
        );
    }

    private static function text(mixed $value, int $max): ?string
    {
        return is_string($value) && trim($value) !== '' ? mb_substr(trim($value), 0, $max) : null;
    }
}
