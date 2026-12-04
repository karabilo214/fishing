<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use App\Modules\Waterbody\Domain\Relief\DepthInterval;
use App\Modules\Waterbody\Domain\Relief\ReliefArtifact;
use App\Modules\Waterbody\Domain\Relief\ReliefTopology;
use Illuminate\Database\ConnectionInterface;
use stdClass;

/** Read-only preparation tool. Never reads simplified display layers or fused/modelled grids. */
final readonly class MeasuredRelief
{
    public const int MAX_ZONES = 2000;

    public function __construct(private ConnectionInterface $db, private MeasuredReliefSource $sources, private ReliefTopology $topology, private ReliefArtifact $artifact) {}

    /** @return array<string,mixed> */
    public function analyse(string $waterbody, string $dataset, ?string $scope = null): array
    {
        $waterbody = strtolower($waterbody);
        return $this->db->transaction(function () use ($waterbody, $dataset, $scope): array {
            $source = $this->sources->lock($waterbody, $dataset, $scope);
            $count = $source->zoneCount;
            $base = $source->metadata;
            /** @var array{lake_ref:string,survey_ref:string}|null $survey */
            $survey = $base['scope'] ?? null;
            if ($count > self::MAX_ZONES) {
                return $this->artifact->build([...$base, 'status' => 'scope_too_large', 'transitions' => [], 'extrema' => []]);
            }
            $rows = $this->db->select(<<<'SQL'
                WITH eligible AS MATERIALIZED (
                    SELECT * FROM waterbody_depth_zones WHERE waterbody_id = ? AND dataset_id = ?
                      AND lake_ref IS NOT NULL AND survey_ref IS NOT NULL AND ST_IsValid(geom)
                      AND (?::text IS NULL OR lake_ref = ?) AND (?::text IS NULL OR survey_ref = ?)
                ), zones AS MATERIALIZED (
                    SELECT a.* FROM eligible a WHERE NOT EXISTS (
                        SELECT 1 FROM eligible b WHERE b.id <> a.id AND a.lake_ref = b.lake_ref
                          AND a.survey_ref = b.survey_ref AND a.geom && b.geom
                          AND ST_Relate(a.geom, b.geom, 'T********')
                    )
                ), pairs AS MATERIALIZED (
                    SELECT a.id AS a, b.id AS b,
                      ST_CollectionExtract(ST_Intersection(ST_Boundary(a.geom), ST_Boundary(b.geom)), 2) AS boundary
                    FROM zones a JOIN zones b ON a.id < b.id AND a.lake_ref = b.lake_ref AND a.survey_ref = b.survey_ref
                      AND a.geom && b.geom AND ST_Touches(a.geom, b.geom)
                ), edges AS MATERIALIZED (
                    SELECT * FROM pairs WHERE NOT ST_IsEmpty(boundary)
                )
                SELECT z.source_id, z.lake_ref, z.survey_ref, z.depth_min_m, z.depth_max_m,
                  ST_AsGeoJSON(ST_Normalize(z.geom),15) AS geometry,
                  COALESCE((SELECT ST_CoveredBy(ST_Boundary(z.geom), ST_UnaryUnion(ST_Collect(e.boundary))) FROM edges e WHERE e.a = z.id OR e.b = z.id), false) AS covered,
                  COALESCE((SELECT json_agg(json_build_object('id',other.source_id,'geometry',ST_AsGeoJSON(ST_Normalize(e.boundary),15)::json) ORDER BY other.source_id) FROM edges e JOIN zones other ON other.id = CASE WHEN e.a = z.id THEN e.b ELSE e.a END WHERE e.a = z.id OR e.b = z.id), '[]'::json) AS neighbors
                FROM zones z ORDER BY z.source_id
                SQL, [$waterbody, $dataset, $survey['lake_ref'] ?? null, $survey['lake_ref'] ?? null, $survey['survey_ref'] ?? null, $survey['survey_ref'] ?? null]);
            $zones = [];
            $evidence = [];
            $edges = [];
            $zoneGeometry = [];
            $boundaryGeometry = [];
            foreach ($rows as $row) {
                /** @var stdClass&object{source_id:string,depth_min_m:float,depth_max_m:float,covered:bool,neighbors:string,geometry:string} $row */
                // Prefix prevents PHP coercing numeric source IDs into integer graph keys.
                $id = 'source:' . $row->source_id;
                $zones[$id] = ['depth' => new DepthInterval((float) $row->depth_min_m, (float) $row->depth_max_m), 'boundary_covered' => $row->covered];
                $evidence[] = ['id' => $id, 'lake_ref' => $row->lake_ref, 'survey_ref' => $row->survey_ref,
                    'depth_min_m' => (float) $row->depth_min_m, 'depth_max_m' => (float) $row->depth_max_m, 'boundary_covered' => $row->covered];
                /** @var array<string,mixed> $geometry */
                $geometry = json_decode($row->geometry, true, flags: JSON_THROW_ON_ERROR);
                $zoneGeometry[$id] = $geometry;
                /** @var list<array{id:string,geometry:array<string,mixed>}> $neighbors */
                $neighbors = json_decode($row->neighbors, true, flags: JSON_THROW_ON_ERROR);
                foreach ($neighbors as $other) {
                    $otherId = 'source:' . $other['id'];
                    $edges[] = [$id, $otherId];
                    $boundaryGeometry[ReliefArtifact::edgeKey($id, $otherId)] = $other['geometry'];
                }
            }
            $analysis = $this->topology->analyse($zones, $edges);
            usort($evidence, static fn(array $a, array $b): int => strcmp($a['id'], $b['id']));
            return $this->artifact->build([...$base, 'status' => $analysis['transitions'] === [] ? 'insufficient_data' : 'available',
                'zones' => $evidence, 'analysed_zone_count' => count($zones), 'excluded_zone_count' => $count - count($zones), ...$analysis], $zoneGeometry, $boundaryGeometry);
        });
    }
}
