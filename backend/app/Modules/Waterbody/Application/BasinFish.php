<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use App\Modules\Waterbody\Infrastructure\Biology\FishHabitatProfiles;
use App\Shared\Contracts\Providers\ImportedDatasetAccess;
use Illuminate\Database\ConnectionInterface;
use stdClass;

/** Basin membership is geographical context, never a lake-presence assertion. */
final readonly class BasinFish
{
    public function __construct(private ConnectionInterface $db, private ImportedDatasetAccess $access, private FishHabitatProfiles $habitats) {}

    /** @return array{basin:array<string,mixed>|null,basin_species:list<array<string,mixed>>,basin_reason:string|null,basin_policy:string,basin_excluded_count:int} */
    public function forWaterbody(string $id): array
    {
        $empty = ['basin' => null, 'basin_species' => [], 'basin_reason' => null, 'basin_policy' => FishHabitatProfiles::POLICY, 'basin_excluded_count' => 0];
        if (! $this->access->allows(FishDistributionImporter::SOURCE)) {
            return [...$empty, 'basin_reason' => 'provider_disabled'];
        }
        if (! $this->db->table('fish_distribution_datasets')->where('id', FishDistributionImporter::SOURCE)->exists()) {
            return [...$empty, 'basin_reason' => 'not_imported'];
        }
        if (! $this->access->allows(FishHabitatProfiles::SOURCE)) {
            return [...$empty, 'basin_reason' => 'habitat_profiles_disabled'];
        }
        $basins = $this->db->select('SELECT b.source_id, b.name, b.realm, w.kind AS waterbody_kind FROM fish_distribution_basins b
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
            if (! is_string($basin->waterbody_kind) || $this->habitats->exclusionReason($row->scientific_name, $basin->waterbody_kind) !== null) {
                $excluded++;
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

        return ['basin' => ['id' => $basin->source_id, 'name' => $basin->name,
            'realm' => $basin->realm, 'dataset_id' => FishDistributionImporter::SOURCE,
            'matching' => 'waterbody_inside_point_in_source_basin', 'data_date' => '2024-12-31'],
            'basin_species' => $species, 'basin_reason' => null,
            'basin_policy' => FishHabitatProfiles::POLICY, 'basin_excluded_count' => $excluded];
    }
}
