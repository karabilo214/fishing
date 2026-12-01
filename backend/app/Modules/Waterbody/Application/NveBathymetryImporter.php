<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use Illuminate\Database\ConnectionInterface;
use InvalidArgumentException;
use stdClass;

/** Published survey observations are stored separately from measured area coverage. */
final readonly class NveBathymetryImporter
{
    private const string DATASET = 'nve-depth-observations';

    public function __construct(private ConnectionInterface $db) {}

    /**
     * @param iterable<int, string> $lines
     * @return array{dataset: string, observations: int, linked_observations: int, waterbodies: int, quarantined: int}
     */
    public function import(iterable $lines, string $fileSha256): array
    {
        return $this->db->transaction(function () use ($lines, $fileSha256): array {
            $started = false;
            foreach ($lines as $line) {
                if (trim($line) === '') {
                    continue;
                }
                $row = json_decode($line, true, 512, JSON_THROW_ON_ERROR);
                if (! is_array($row)) {
                    throw new InvalidArgumentException('JSON object required.');
                }
                if (! $started) {
                    $header = $row['dataset'] ?? null;
                    if (! is_array($header) || ($header['id'] ?? null) !== self::DATASET
                        || ! is_string($header['input_sha256'] ?? null)
                        || preg_match('/^[a-f0-9]{64}$/D', $header['input_sha256']) !== 1
                        || preg_match('/^[a-f0-9]{64}$/D', $fileSha256) !== 1) {
                        throw new InvalidArgumentException('Pinned NVE snapshot required.');
                    }
                    $this->db->statement(<<<'SQL'
                        INSERT INTO bathymetry_datasets (id, provider, title, kind, mode, licence, attribution,
                            source_srid, quality, vertical_reference, input_sha256, file_sha256, imported_at)
                        VALUES (?, 'NVE', 'NVE lake soundings and contours', 'measured_observations', 'C', 'NLOD 1.0',
                            'Norges vassdrags- og energidirektorat (NVE)', 4326, 'published_survey_observations',
                            'Published survey reference; see per-lake metadata. Absolute datum unconfirmed.', ?, ?, now())
                        ON CONFLICT (id) DO UPDATE SET input_sha256 = EXCLUDED.input_sha256,
                            file_sha256 = EXCLUDED.file_sha256, imported_at = now()
                        SQL, [self::DATASET, $header['input_sha256'], $fileSha256]);
                    $this->db->delete('DELETE FROM bathymetry_observations WHERE dataset_id = ?', [self::DATASET]);
                    $this->db->delete('DELETE FROM bathymetry_surveys WHERE dataset_id = ?', [self::DATASET]);
                    $started = true;
                    continue;
                }
                $p = $row['properties'] ?? null;
                $geometry = $row['geometry'] ?? null;
                $kind = $row['kind'] ?? null;
                if (! is_array($p) || ! is_array($geometry) || ! in_array($kind, ['survey_catalogue', 'depth_points', 'depth_contours'], true)
                    || ! in_array($p['review_status'] ?? null, ['published', 'quarantined'], true)
                    || ! is_int($p['objectid'] ?? null) || ! is_int($p['vatnlnr'] ?? null)) {
                    throw new InvalidArgumentException('Typed NVE observation required.');
                }
                $geom = json_encode($geometry, JSON_THROW_ON_ERROR);
                $metadata = json_encode($p, JSON_THROW_ON_ERROR);
                if ($kind === 'survey_catalogue') {
                    if (! in_array($geometry['type'] ?? null, ['Polygon', 'MultiPolygon'], true)) {
                        throw new InvalidArgumentException('Survey polygon required.');
                    }
                    $this->db->statement(
                        'INSERT INTO bathymetry_surveys (dataset_id, lake_ref, review_status, metadata, geom)
                        VALUES (?, ?, ?, ?::jsonb, ST_Multi(ST_GeomFromGeoJSON(?)))',
                        [self::DATASET, (string) $p['vatnlnr'], $p['review_status'], $metadata, $geom],
                    );
                } else {
                    if (! in_array($geometry['type'] ?? null, $kind === 'depth_points' ? ['Point'] : ['LineString', 'MultiLineString'], true)) {
                        throw new InvalidArgumentException('Observation geometry does not match its kind.');
                    }
                    $depth = $p['dybde_m'] ?? null;
                    if ($depth !== null && ((! is_float($depth) && ! is_int($depth)) || ! is_finite((float) $depth))) {
                        throw new InvalidArgumentException('Finite published depth required.');
                    }
                    if ($depth !== null && $depth < 0 && $p['review_status'] !== 'quarantined') {
                        throw new InvalidArgumentException('Negative depths require quarantine.');
                    }
                    $this->db->statement(
                        'INSERT INTO bathymetry_observations (dataset_id, source_id, lake_ref, source_value_m, depth_m, review_status, metadata, geom)
                        VALUES (?, ?, ?, ?, ?, ?, ?::jsonb, ST_GeomFromGeoJSON(?))',
                        [self::DATASET, $kind . ':' . $p['objectid'], (string) $p['vatnlnr'], $depth,
                            $p['review_status'] === 'published' ? $depth : null, $p['review_status'], $metadata, $geom],
                    );
                }
            }
            if (! $started) {
                throw new InvalidArgumentException('NVE header required.');
            }
            $this->link();
            $summary = $this->db->selectOne('SELECT count(*) AS observations,
                count(*) FILTER (WHERE waterbody_id IS NOT NULL) AS linked,
                count(DISTINCT waterbody_id) AS waterbodies,
                count(*) FILTER (WHERE review_status = ?) AS quarantined
                FROM bathymetry_observations WHERE dataset_id = ?', ['quarantined', self::DATASET]);
            if (! $summary instanceof stdClass || ! is_numeric($summary->observations) || (int) $summary->observations === 0) {
                throw new InvalidArgumentException('NVE observations required.');
            }

            return ['dataset' => self::DATASET, 'observations' => (int) $summary->observations,
                'linked_observations' => is_numeric($summary->linked) ? (int) $summary->linked : 0,
                'waterbodies' => is_numeric($summary->waterbodies) ? (int) $summary->waterbodies : 0,
                'quarantined' => is_numeric($summary->quarantined) ? (int) $summary->quarantined : 0];
        });
    }

    private function link(): void
    {
        // Require one unambiguous outline covering >=90% of the published survey area.
        // Small missing lakes and ambiguous matches remain unlinked, never nearest-neighbour guesses.
        $this->db->statement(<<<'SQL'
            WITH candidates AS (
                SELECT s.lake_ref, w.id AS waterbody_id
                FROM bathymetry_surveys s JOIN waterbodies w ON w.geom && s.geom AND ST_Intersects(w.geom, s.geom)
                WHERE s.dataset_id = ? AND ST_Area(s.geom::geography) > 0
                    AND ST_Area(ST_Intersection(w.geom, s.geom)::geography) / ST_Area(s.geom::geography) >= 0.9
            ), unique_matches AS (
                SELECT lake_ref, (array_agg(waterbody_id))[1] AS waterbody_id
                FROM candidates GROUP BY lake_ref HAVING count(*) = 1
            )
            UPDATE bathymetry_surveys s SET waterbody_id = m.waterbody_id
            FROM unique_matches m WHERE s.dataset_id = ? AND s.lake_ref = m.lake_ref
            SQL, [self::DATASET, self::DATASET]);
        $this->db->statement(
            'UPDATE bathymetry_observations o SET waterbody_id = s.waterbody_id,
            depth_m = CASE WHEN s.review_status = ? THEN NULL ELSE o.depth_m END,
            review_status = CASE WHEN s.review_status = ? THEN ? ELSE o.review_status END
            FROM bathymetry_surveys s WHERE o.dataset_id = ? AND s.dataset_id = o.dataset_id AND s.lake_ref = o.lake_ref',
            ['quarantined', 'quarantined', 'quarantined', self::DATASET],
        );
    }
}
