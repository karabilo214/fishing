<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use App\Modules\Waterbody\Domain\Relief\ReliefArtifact;
use App\Modules\Waterbody\Domain\Relief\ReliefTopology;
use App\Shared\Contracts\Providers\ImportedDatasetAccess;
use Illuminate\Database\ConnectionInterface;
use stdClass;

/** Source identity and permission checks shared by calculation and snapshot reads. */
final readonly class MeasuredReliefSource
{
    public function __construct(private ConnectionInterface $db, private ImportedDatasetAccess $access) {}

    /** Caller must retain the transaction through use of this source snapshot. */
    public function lock(string $waterbody, string $dataset, ?string $scope = null): ReliefSource
    {
        if (!$this->db->table('waterbodies')->where('id', $waterbody)->exists()) {
            throw new ReliefSourceException('not_found', 'Unknown waterbody.');
        }
        $source = $this->db->table('bathymetry_datasets')->where('id', $dataset)->sharedLock()->first();
        if ($source === null) {
            throw new ReliefSourceException('not_found', 'Unknown dataset.');
        }
        if ($source->mode !== 'A' || $source->kind !== 'measured_depth_zones') {
            throw new ReliefSourceException('unsupported_source', 'A measured depth-zone dataset is required.');
        }
        if (!$this->access->allows($dataset)) {
            throw new ReliefSourceException('provider_disabled', 'Dataset is unavailable in the provider registry.');
        }
        $query = $this->db->table('waterbody_depth_zones')->where('waterbody_id', $waterbody)->where('dataset_id', $dataset);
        $scopeMetadata = null;
        if ($scope !== null) {
            $scopeMetadata = $this->resolveScope($waterbody, $dataset, $scope);
            $query->where('lake_ref', $scopeMetadata['lake_ref'])->where('survey_ref', $scopeMetadata['survey_ref']);
        }
        $count = $query->count();
        $metadata = ['schema_version' => ReliefTopology::VERSION, 'waterbody_id' => $waterbody, 'dataset_id' => $dataset,
            'source_sha256' => $source->file_sha256, 'topology_version' => ReliefTopology::VERSION,
            'licence' => $source->licence, 'attribution' => $source->attribution, 'quality' => $source->quality, 'scale' => $source->scale,
            'data_date' => $source->data_date, 'vertical_reference' => $source->vertical_reference,
            'not_for_navigation' => true, 'water_level_adjustment' => 'not_applied', 'zone_count' => $count];
        if ($scopeMetadata !== null) {
            $metadata['scope'] = $scopeMetadata;
        }
        $hash = hash_init('sha256');
        hash_update($hash, json_encode([$scope === null ? ReliefArtifact::VERSION : ReliefArtifact::SCOPED_VERSION, MeasuredRelief::MAX_ZONES, $metadata], JSON_THROW_ON_ERROR));
        // Oversized scopes have no geometry output; do not scan unbounded geometry for an empty result.
        if ($count <= MeasuredRelief::MAX_ZONES) {
            foreach ($query->select(['source_id', 'lake_ref', 'survey_ref', 'depth_min_m', 'depth_max_m'])
                ->selectRaw("encode(sha256(ST_AsEWKB(geom)), 'hex') AS geometry_sha256")
                ->orderByRaw('source_id COLLATE "C"')->cursor() as $row) {
                hash_update($hash, json_encode((array) $row, JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION));
            }
        }
        return new ReliefSource($metadata, $count, hash_final($hash));
    }
    /** Complete survey groups only; missing survey references are never guessed.
     * @return list<array{key:string,kind:string,lake_ref:string,survey_ref:string,zone_count:int,within_zone_budget:bool}>
     */
    public function scopes(string $waterbody, string $dataset): array
    {
        $waterbody = strtolower($waterbody);
        return $this->db->transaction(function () use ($waterbody, $dataset): array {
            $this->lock($waterbody, $dataset);
            return $this->scopeRows($waterbody, $dataset);
        });
    }

    /** @return list<array{key:string,kind:string,lake_ref:string,survey_ref:string,zone_count:int,within_zone_budget:bool}> */
    private function scopeRows(string $waterbody, string $dataset): array
    {
        $rows = $this->db->table('waterbody_depth_zones')->where('waterbody_id', $waterbody)->where('dataset_id', $dataset)
            ->whereNotNull('lake_ref')->whereNotNull('survey_ref')->select(['lake_ref', 'survey_ref'])
            ->selectRaw('count(*) AS zone_count')->groupBy('lake_ref', 'survey_ref')->get();
        $scopes = [];
        foreach ($rows as $row) {
            /** @var stdClass&object{zone_count:int|string,lake_ref:string,survey_ref:string} $row */
            $count = (int) $row->zone_count;
            $scopes[] = ['key' => hash('sha256', json_encode([$waterbody, $dataset, $row->lake_ref, $row->survey_ref], JSON_THROW_ON_ERROR)),
                'kind' => 'survey', 'lake_ref' => (string) $row->lake_ref, 'survey_ref' => (string) $row->survey_ref,
                'zone_count' => $count, 'within_zone_budget' => $count <= MeasuredRelief::MAX_ZONES];
        }
        usort($scopes, static fn(array $a, array $b): int => strcmp($a['key'], $b['key']));
        return $scopes;
    }

    /** @return array{key:string,kind:string,lake_ref:string,survey_ref:string,zone_count:int,within_zone_budget:bool} */
    private function resolveScope(string $waterbody, string $dataset, string $key): array
    {
        foreach ($this->scopeRows($waterbody, $dataset) as $scope) {
            if ($scope['key'] === $key) {
                return $scope;
            }
        }
        throw new ReliefSourceException('not_found', 'Unknown survey scope.');
    }

}
