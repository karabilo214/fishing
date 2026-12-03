<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use Illuminate\Database\ConnectionInterface;
use InvalidArgumentException;
use JsonException;
use stdClass;

/**
 * Imports names of standing waters prepared by `tools/geodata/osm_names.py` (ODbL, ADR-0017).
 *
 * A named OSM polygon names the waterbody its inside point falls in only when their areas
 * differ at most twofold: a bay or a pond inside a big lake never renames the lake, and an
 * outline that merges several lakes gets no single name. Of several fitting polygons the one
 * closest in area wins. A region re-import replaces only that region's names.
 */
final readonly class OsmNamesImporter
{
    /** Names of other sources with a smaller number win (SYKE surveys use 10). */
    public const int PRIORITY = 20;

    private const float MAX_AREA_RATIO = 2.0;

    public function __construct(private ConnectionInterface $db) {}

    /**
     * @param iterable<int, string> $lines
     * @return array{dataset: string, names: int, waterbodies: int}
     */
    public function import(iterable $lines, string $fileSha256, int $batchSize = 1000, bool $aliasesOnly = false): array
    {
        return $this->db->transaction(function () use ($lines, $fileSha256, $batchSize, $aliasesOnly): array {
            // Inside an outer transaction (savepoint) ON COMMIT has not dropped an earlier one yet.
            $this->db->statement('DROP TABLE IF EXISTS pg_temp.osm_names_import');
            $this->db->statement('CREATE TEMP TABLE osm_names_import (osm_id varchar(32), name varchar(100), point geometry(Point, 4326),
                area_m2 double precision, localized_names jsonb NOT NULL) ON COMMIT DROP');
            $dataset = null;
            $direct = false;
            $batch = [];
            $names = 0;
            foreach ($lines as $number => $line) {
                if (trim($line) === '') {
                    continue;
                }
                $decoded = self::decode($line, $number + 1);
                if ($dataset === null) {
                    $header = $decoded['dataset'] ?? null;
                    $direct = is_array($header) && ($header['kind'] ?? null) === 'waterbody_source_aliases';
                    if ($direct && ! $aliasesOnly) {
                        throw new InvalidArgumentException('Source-record aliases require --aliases-only.');
                    }
                    $dataset = $this->dataset($decoded, $fileSha256);
                    continue;
                }
                $batch[] = self::row($decoded, $number + 1, $direct);
                if (count($batch) >= $batchSize) {
                    $names += $this->flush($batch);
                    $batch = [];
                }
            }
            if ($dataset === null) {
                throw new InvalidArgumentException('Dataset header required.');
            }
            if ($batch !== []) {
                $names += $this->flush($batch);
            }
            $this->db->delete('DELETE FROM waterbody_localized_names WHERE dataset_id = ?', [$dataset]);
            if (! $aliasesOnly) {
                $this->db->delete('DELETE FROM waterbody_names WHERE dataset_id = ?', [$dataset]);
                $this->db->statement(
                    'INSERT INTO waterbody_names (waterbody_id, dataset_id, name, priority, source_ref)
                 SELECT DISTINCT ON (w.id) w.id, ?, o.name, ?, o.osm_id
                 FROM osm_names_import o
                 JOIN waterbodies w ON ST_Intersects(w.geom, o.point)
                 WHERE o.name IS NOT NULL AND o.area_m2 BETWEEN w.area_m2 / ? AND w.area_m2 * ?
                 ORDER BY w.id, abs(ln(o.area_m2 / w.area_m2)), o.osm_id',
                    [$dataset, self::PRIORITY, self::MAX_AREA_RATIO, self::MAX_AREA_RATIO],
                );
            }
            $this->db->statement(
                'INSERT INTO waterbody_localized_names (waterbody_id,dataset_id,language,name,priority,source_ref,licence,attribution)
                 SELECT DISTINCT ON (w.id,a.key) w.id,?,a.key,a.value,?,o.osm_id,d.licence,d.attribution
                 FROM osm_names_import o JOIN waterbodies w ON ' . ($direct ? "w.source='osm-rivers' AND w.source_id=o.osm_id" : "ST_Intersects(w.geom,o.point) AND w.kind IN ('lake','reservoir','regulated_lake')") . '
                 JOIN name_datasets d ON d.id=? CROSS JOIN LATERAL jsonb_each_text(o.localized_names) a
                 WHERE ' . ($direct ? '? = ?' : 'o.area_m2 BETWEEN w.area_m2 / ? AND w.area_m2 * ?') . '
                 ORDER BY w.id,a.key,abs(ln(o.area_m2/w.area_m2)),o.osm_id',
                [$dataset,self::PRIORITY,$dataset,self::MAX_AREA_RATIO,self::MAX_AREA_RATIO],
            );
            $linked = $this->db->selectOne($aliasesOnly
                ? 'SELECT count(DISTINCT waterbody_id) AS n FROM waterbody_localized_names WHERE dataset_id = ?'
                : 'SELECT count(*) AS n FROM waterbody_names WHERE dataset_id = ?', [$dataset]);

            return [
                'dataset' => $dataset,
                'names' => $names,
                'waterbodies' => $linked instanceof stdClass && is_numeric($linked->n) ? (int) $linked->n : 0,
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

    /** @param array<string, mixed> $header */
    private function dataset(array $header, string $fileSha256): string
    {
        $d = $header['dataset'] ?? null;
        if (! is_array($d)) {
            throw new InvalidArgumentException('Line 1: dataset header required.');
        }
        $id = $d['id'] ?? null;
        if (! is_string($id) || preg_match('/^osm-[a-z0-9-]{2,60}$/D', $id) !== 1) {
            throw new InvalidArgumentException('OSM dataset id required.');
        }
        if (! in_array($d['kind'] ?? null, ['waterbody_names', 'waterbody_source_aliases'], true) || ($d['licence'] ?? null) !== 'ODbL 1.0') {
            throw new InvalidArgumentException('ODbL waterbody names required.');
        }
        $input = $d['input_sha256'] ?? null;
        if (! is_string($input) || preg_match('/^[a-f0-9]{64}$/D', $input) !== 1) {
            throw new InvalidArgumentException('Dataset input checksum required.');
        }
        $date = $d['data_date'] ?? null;
        if ($date !== null && (! is_string($date) || preg_match('/^\d{4}-\d{2}-\d{2}$/D', $date) !== 1)) {
            throw new InvalidArgumentException('Dataset date must be YYYY-MM-DD.');
        }
        $text = static fn(string $key, int $max): string => is_string($d[$key] ?? null) && trim($d[$key]) !== ''
            ? mb_substr(trim($d[$key]), 0, $max)
            : throw new InvalidArgumentException("Dataset {$key} required.");
        $region = is_string($d['region'] ?? null) ? mb_substr($d['region'], 0, 128) : null;

        $this->db->statement(
            'INSERT INTO name_datasets (id, provider, title, licence, attribution, region, data_date, input_sha256, file_sha256, imported_at)
             VALUES (?, ?, ?, ?, ?, ?, ?::date, ?, ?, now())
             ON CONFLICT (id) DO UPDATE SET provider = EXCLUDED.provider, title = EXCLUDED.title, licence = EXCLUDED.licence,
                attribution = EXCLUDED.attribution, region = EXCLUDED.region, data_date = EXCLUDED.data_date,
                input_sha256 = EXCLUDED.input_sha256, file_sha256 = EXCLUDED.file_sha256, imported_at = now()',
            [$id, $text('provider', 255), $text('title', 255), 'ODbL 1.0', $text('attribution', 255), $region, $date, $input, $fileSha256],
        );

        return $id;
    }

    /**
     * @param array<string, mixed> $item
     * @return list<string|float|null>
     */
    private static function row(array $item, int $number, bool $direct): array
    {
        $id = $item['osm_id'] ?? null;
        $name = $item['name'] ?? null;
        $lat = $direct ? 0 : ($item['latitude'] ?? null);
        $lon = $direct ? 0 : ($item['longitude'] ?? null);
        $area = $direct ? 1 : ($item['area_m2'] ?? null);
        $localized = LocalizedWaterbodyNames::read($item['names'] ?? null, $item['name_en'] ?? null);
        if (! is_string($id) || preg_match('/^[wr]\d{1,15}$/D', $id) !== 1 || ($name !== null && (!is_string($name) || trim($name) === '')) || ($name === null && $localized === []) || ($direct && ($item['source'] ?? null) !== 'osm-rivers')
            || ! is_numeric($lat) || abs((float) $lat) > 90 || ! is_numeric($lon) || abs((float) $lon) > 180
            || ! is_numeric($area) || (float) $area <= 0) {
            throw new InvalidArgumentException("Line {$number}: OSM id, name, point and area required.");
        }

        return [$id, $name === null ? null : mb_substr(trim($name), 0, 100), (float) $lon, (float) $lat, (float) $area, json_encode((object) $localized, JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE)];
    }

    /** @param list<list<string|float|null>> $rows */
    private function flush(array $rows): int
    {
        $values = implode(',', array_fill(0, count($rows), '(?, ?, ST_SetSRID(ST_MakePoint(?, ?), 4326), ?, ?::jsonb)'));
        $this->db->statement(
            "INSERT INTO osm_names_import (osm_id, name, point, area_m2, localized_names) VALUES {$values}",
            array_merge(...$rows),
        );

        return count($rows);
    }
}
