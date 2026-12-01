<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use App\Shared\Contracts\Providers\ImportedDatasetAccess;
use Illuminate\Database\ConnectionInterface;
use stdClass;
use UnexpectedValueException;

final readonly class BathymetryObservationQueries
{
    public function __construct(private ConnectionInterface $db, private ImportedDatasetAccess $access) {}

    public function page(string $waterbody, int $limit, string $after = ''): ?BathymetryObservationPage
    {
        if ($this->db->selectOne('SELECT id FROM waterbodies WHERE id = ?', [$waterbody]) === null) {
            return null;
        }
        if (! $this->access->allows('nve-depth-observations')) {
            return new BathymetryObservationPage($waterbody, [], null, 0, false);
        }
        $rows = $this->db->select(<<<'SQL'
            SELECT o.source_id, o.lake_ref, o.depth_m, ST_AsGeoJSON(o.geom, 7) AS geometry,
                s.metadata->>'oppmaltaar' AS survey_year, s.metadata->>'oppmaltmetode' AS survey_method,
                s.metadata->>'oppmaltvannstand_m' AS reference_water_level_m,
                d.id AS dataset, d.licence, d.attribution, d.vertical_reference
            FROM bathymetry_observations o JOIN bathymetry_datasets d ON d.id = o.dataset_id
                LEFT JOIN bathymetry_surveys s ON s.dataset_id = o.dataset_id AND s.lake_ref = o.lake_ref
            WHERE o.waterbody_id = ? AND o.dataset_id = 'nve-depth-observations'
                AND o.review_status = 'published' AND o.depth_m IS NOT NULL AND o.source_id > ?
            ORDER BY o.source_id LIMIT ?
            SQL, [$waterbody, $after, $limit + 1]);
        $more = count($rows) > $limit;
        $features = [];
        $cursor = null;
        foreach (array_slice($rows, 0, $limit) as $row) {
            if (! $row instanceof stdClass || ! is_string($row->geometry) || ! is_string($row->source_id) || ! is_numeric($row->depth_m)) {
                throw new UnexpectedValueException('Bathymetry observation expected.');
            }
            /** @var array<string, mixed> $geometry */
            $geometry = json_decode($row->geometry, true, 512, JSON_THROW_ON_ERROR);
            $features[] = [
                'type' => 'Feature', 'geometry' => $geometry,
                'properties' => [
                    'source_id' => $row->source_id, 'lake_ref' => $row->lake_ref,
                    'depth_m' => (float) $row->depth_m, 'dataset' => $row->dataset,
                    'licence' => $row->licence, 'attribution' => $row->attribution,
                    'vertical_reference' => $row->vertical_reference,
                    'survey_year' => is_numeric($row->survey_year) ? (int) $row->survey_year : null,
                    'survey_method' => $row->survey_method,
                    'reference_water_level_m' => is_numeric($row->reference_water_level_m) ? (float) $row->reference_water_level_m : null,
                    'vertical_datum_verified' => false,
                ],
            ];
            $cursor = $row->source_id;
        }
        $withheld = $this->db->selectOne("SELECT count(*) AS n FROM bathymetry_observations WHERE waterbody_id = ? AND review_status = 'quarantined'", [$waterbody]);

        return new BathymetryObservationPage(
            $waterbody,
            $features,
            $more ? $cursor : null,
            $withheld instanceof stdClass && is_numeric($withheld->n) ? (int) $withheld->n : 0,
        );
    }
}
