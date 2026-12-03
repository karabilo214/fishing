<?php

declare(strict_types=1);

namespace App\Modules\Species\Application;

use App\Modules\Species\Domain\PreparedCatalogue;
use App\Modules\Species\Infrastructure\Import\ResearchSnapshot;
use Illuminate\Database\ConnectionInterface;
use LogicException;

final readonly class CatalogueImporter
{
    public function __construct(private ResearchSnapshot $snapshot, private ConnectionInterface $db) {}
    public function prepare(string $source, string $sourceSha, string $report, string $reportSha): PreparedCatalogue
    {
        return $this->snapshot->prepare($source, $sourceSha, $report, $reportSha);
    }
    /**
     * @return array{version:string,count:int,replayed:bool} */
    public function publish(PreparedCatalogue $stage): array
    {
        return $this->db->transaction(function () use ($stage): array {
            $control = $this->db->table('species_catalogue_control')->where('id', 1)->lockForUpdate()->first();
            if ($control === null) {
                throw new LogicException('Species catalogue control is unavailable.');
            }
            $existing = $this->db->table('species_catalogue_releases')->where('version', $stage->version)->first();
            if ($existing !== null) {
                if (!$existing->sealed || $existing->source_sha256 !== $stage->sourceSha256 || $existing->report_sha256 !== $stage->reportSha256) {
                    throw new LogicException('Conflicting species release provenance.');
                }
                return ['version' => $stage->version,'count' => $stage->count,'replayed' => true];
            }
            $this->db->table('species_catalogue_releases')->insert(['version' => $stage->version,'count' => $stage->count,'canonical_bytes' => $stage->canonicalBytes,'canonical_gzip_bytes' => $stage->canonicalGzipBytes,'sources' => json_encode($stage->sources, JSON_THROW_ON_ERROR),
                'source_report' => json_encode($stage->report, JSON_THROW_ON_ERROR),'source_sha256' => $stage->sourceSha256,'report_sha256' => $stage->reportSha256,'published_at' => now('UTC')]);
            $batch = [];
            $identities = [];
            $digest = hash_init('sha256');
            foreach ($stage->entries() as $row) {
                /** @var array{id:string,scientific_name:string,source_records:list<array{provider:string,accepted_provider_id:?string}>} $data */
                $data = json_decode($row['payload'], true, 64, JSON_THROW_ON_ERROR);
                if ($data['id'] !== $row['id'] || $data['scientific_name'] !== $row['scientific_name']) {
                    throw new LogicException('Species stage identity mismatch.');
                }
                $col = null;
                foreach ($data['source_records'] as $source) {
                    if ($source['provider'] === 'col') {
                        $col = $source['accepted_provider_id'];
                    }
                }
                if (!is_string($col)) {
                    throw new LogicException('Missing species identity.');
                }
                $identities[] = ['id' => $row['id'],'col_id' => $col];
                hash_update($digest, $row['payload'] . "\n");
                $batch[] = ['version' => $stage->version,'id' => $row['id'],'scientific_name' => $row['scientific_name'],'canonical_json' => $row['payload']];
                if (count($batch) === 250) {
                    $this->db->table('fish_species')->insertOrIgnore($identities);
                    $this->db->table('species_catalogue_entries')->insert($batch);
                    $batch = [];
                    $identities = [];
                }
            }
            if ($batch !== []) {
                $this->db->table('fish_species')->insertOrIgnore($identities);
                $this->db->table('species_catalogue_entries')->insert($batch);
            }
            if ($this->db->table('species_catalogue_entries')->where('version', $stage->version)->count() !== $stage->count) {
                throw new LogicException('Incomplete species catalogue stage.');
            }
            if (!hash_equals($stage->version, hash_final($digest))) {
                throw new LogicException('Species catalogue stage checksum mismatch.');
            }
            $this->db->table('species_catalogue_releases')->where('version', $stage->version)->update(['sealed' => true]);
            $this->db->table('species_catalogue_control')->where('id', 1)->update(['active_version' => $stage->version]);
            return ['version' => $stage->version,'count' => $stage->count,'replayed' => false];
        });
    }
}
