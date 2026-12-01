<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use App\Modules\Waterbody\Infrastructure\Biology\FishGeographyLists;
use App\Modules\Waterbody\Infrastructure\Biology\FishHabitatProfiles;
use App\Shared\Contracts\Providers\ImportedDatasetAccess;
use Illuminate\Database\ConnectionInterface;
use stdClass;

/** Basin membership is geographical context, never a lake-presence assertion. */
final readonly class BasinFish
{
    public function __construct(private ConnectionInterface $db, private ImportedDatasetAccess $access, private FishHabitatProfiles $habitats, private FishGeographyLists $geography) {}

    /** @return array{basin:array<string,mixed>|null,basin_species:list<array<string,mixed>>,basin_reason:string|null,basin_policy:string,basin_excluded_count:int} */
    public function forWaterbody(string $id): array
    {
        $empty = ['basin' => null, 'basin_species' => [], 'basin_reason' => null, 'basin_policy' => FishGeographyLists::POLICY, 'basin_excluded_count' => 0, 'geography' => null];
        if (! $this->access->allows(FishDistributionImporter::SOURCE)) {
            return [...$empty, 'basin_reason' => 'provider_disabled'];
        }
        if (! $this->db->table('fish_distribution_datasets')->where('id', FishDistributionImporter::SOURCE)->exists()) {
            return [...$empty, 'basin_reason' => 'not_imported'];
        }
        if (! $this->access->allows(FishHabitatProfiles::SOURCE)) {
            return [...$empty, 'basin_reason' => 'habitat_profiles_disabled'];
        }
        if (! $this->access->allows(FishGeographyLists::SOURCE)) {
            return [...$empty, 'basin_reason' => 'geography_lists_disabled'];
        }
        $basins = $this->db->select('SELECT b.source_id, b.name, b.realm, w.kind AS waterbody_kind, w.country_code, w.name AS waterbody_name, ST_Y(w.centroid) AS latitude, ST_X(w.centroid) AS longitude FROM fish_distribution_basins b
            JOIN waterbodies w ON w.id = ? AND ST_Covers(b.geom,w.centroid)
            WHERE b.dataset_id = ? ORDER BY b.source_id LIMIT 2', [$id, FishDistributionImporter::SOURCE]);
        if (count($basins) !== 1 || ! $basins[0] instanceof stdClass || ! is_string($basins[0]->source_id)) {
            return [...$empty, 'basin_reason' => $basins === [] ? 'outside_coverage' : 'ambiguous_basin'];
        }
        $basin = $basins[0];
        $rows = $this->db->select('SELECT s.scientific_name, s.biological_species_id, s.family
            FROM fish_distribution_links l JOIN fish_distribution_species s
            ON s.dataset_id = l.dataset_id AND s.scientific_name = l.scientific_name
            WHERE l.dataset_id = ? AND l.basin_id = ? ORDER BY s.scientific_name', [FishDistributionImporter::SOURCE, $basin->source_id]);
        $species = [];
        $excluded = 0;
        foreach ($rows as $row) {
            if (! $row instanceof stdClass || ! is_string($row->scientific_name)) {
                continue;
            }
            $species[] = ['scientific_name' => $row->scientific_name,
                'biological_species_id' => $row->biological_species_id,
                'family' => $row->family, 'presence_scope' => 'basin_context',
                'evidence' => [['url' => 'https://doi.org/10.5281/zenodo.19511163',
                    'licence' => 'CC BY 4.0', 'date' => '2024-12-31',
                    'scope' => 'drainage_basin_context_not_waterbody_presence',
                    'attribution' => 'Ding (2026), Tedesco et al. (2017)', 'basin_id' => $basin->source_id]]];
        }

        $geo = $this->geography->candidates(
            $species,
            is_string($basin->country_code) ? $basin->country_code : '',
            is_string($basin->waterbody_kind) ? $basin->waterbody_kind : '',
            is_string($basin->waterbody_name) ? $basin->waterbody_name : null,
            is_numeric($basin->latitude) ? (float) $basin->latitude : NAN,
            is_numeric($basin->longitude) ? (float) $basin->longitude : NAN,
        );
        $excluded += $geo['excluded'];
        $species = [];
        foreach ($geo['species'] as $candidate) {
            // A reviewed river inventory is stronger than a global habitat descriptor.
            if (($candidate['presence_scope'] ?? null) !== 'river_context' && (! is_string($candidate['scientific_name']) || ! is_string($basin->waterbody_kind) || $this->habitats->exclusionReason($candidate['scientific_name'], $basin->waterbody_kind) !== null)) {
                $excluded++;
                continue;
            }
            $species[] = $candidate;
        }

        return ['basin' => ['id' => $basin->source_id, 'name' => $basin->name,
            'realm' => $basin->realm, 'dataset_id' => FishDistributionImporter::SOURCE,
            'matching' => 'waterbody_inside_point_in_source_basin', 'data_date' => '2024-12-31'],
            'basin_species' => $species, 'basin_reason' => null,
            'basin_policy' => FishGeographyLists::POLICY, 'basin_excluded_count' => $excluded, 'geography' => $geo['geography']];
    }
}
