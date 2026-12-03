<?php

declare(strict_types=1);

namespace Tests\Support;

use App\Modules\Species\Domain\CanonicalJson;
use Closure;
use PDO;
use Ramsey\Uuid\Uuid;
use RuntimeException;

final readonly class SpeciesSnapshotFixture
{
    public function __construct(public string $source, public string $report) {}
    /** @param (Closure(array<string,mixed>):array<string,mixed>)|null $mutate */
    public static function create(int $count = 2, ?Closure $mutate = null): self
    {
        $source = tempnam(sys_get_temp_dir(), 'species-test-source-');
        $report = tempnam(sys_get_temp_dir(), 'species-test-report-');
        if ($source === false || $report === false) {
            throw new RuntimeException('Fixture file unavailable.');
        }
        $db = new PDO('sqlite:' . $source);
        $db->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
        $db->exec('CREATE TABLE species(id TEXT PRIMARY KEY,scientific_name TEXT UNIQUE,extinct INTEGER,payload TEXT);CREATE TABLE catalog_metadata(key TEXT PRIMARY KEY,value TEXT)');
        $insert = $db->prepare('INSERT INTO species VALUES (?,?,?,?)');
        $digest = hash_init('sha256');
        $db->beginTransaction();
        for ($i = 1;$i <= $count;$i++) {
            $raw = self::entry($i);
            if ($mutate !== null) {
                $raw = $mutate($raw);
            }
            $json = json_encode($raw, JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_PRESERVE_ZERO_FRACTION);
            $insert->execute([$raw['id'],$raw['scientific_name'],$raw['extinct'],$json]);
            hash_update($digest, $json);
        }
        $metadata = ['schema' => 'fishtactix.species-merge/v1','catalog_sha256' => hash_final($digest),'matching_policy' => 'exact_unique_scientific_name_in_one_accepted_col_release','extinction_policy' => 'exclude_any_explicit_true_keep_unknown_as_unknown',
            'index_rules_activated' => false,'permission' => ['source' => 'fishbase','status' => 'confirmed_by_project_owner','reference' => 'owner-confirmed:2026-11-29'],
            'statistics' => ['species' => $count,'species_with_conflicts' => 0,'extinction_unknown' => $count,'enriched_species' => $count],'excluded_extinct_source_ids' => [],'unmatched_fishbase' => [],'ambiguous_matches' => []];
        $bytes = CanonicalJson::encode($metadata);
        $db->prepare('INSERT INTO catalog_metadata VALUES (?,?)')->execute(['merge_report',$bytes]);
        $db->commit();
        file_put_contents($report, $bytes);
        return new self($source, $report);
    }
    /** @return array<string,mixed> */
    public static function entry(int $i): array
    {
        $colId = 'TEST' . $i;
        $col = 'col:317005:' . $colId;
        $fish = 'fishbase:' . $i;
        $name = 'Perca exemplar' . $i;
        $classification = ['kingdom' => 'Animalia','phylum' => 'Chordata','class' => 'Teleostei','order' => 'Perciformes','family' => 'Percidae','genus' => 'Perca'];
        $colSource = ['provider' => 'col','provider_version' => '317005','source_id' => 'species_col_base','taxon_id' => $col,'scientific_name' => $name,'taxonomic_status' => 'accepted','accepted_name' => $name,'accepted_provider_id' => $colId,'classification' => $classification,
            'extinct' => null,'review_status' => 'requires_review','rights_review' => 'required_before_release','eligible_for_production' => false,'dataset_title' => 'Catalogue of Life','dataset_license' => 'cc by',
            'source_locator' => 'https://api.checklistbank.org/dataset/317005/nameusage/' . $colId,'provenance' => ['asset_url' => 'https://api.checklistbank.org/dataset/317005/nameusage/search?rank=species&offset=0','sha256' => str_repeat('a', 64),'fetched_at' => '2026-12-03T00:00:00+00:00',
                'source' => ['id' => 'species_col_base','license' => 'cc by','rights' => 'open_license','rights_url' => 'https://creativecommons.org/licenses/by/4.0/','attribution' => 'Catalogue of Life / synthetic Δ','doi' => '10.48580/example','version' => '2026-11-11']]];
        $fishSource = ['provider' => 'fishbase','provider_version' => '26.06','source_id' => 'species_fishbase','taxon_id' => $fish,'scientific_name' => $name,'taxonomic_status' => 'not_verified','accepted_name' => null,'accepted_provider_id' => null,'classification' => ['genus' => 'Perca'],'extinct' => null,
            'review_status' => 'requires_review','rights_review' => 'permission_confirmed_by_project_owner','eligible_for_production' => false,'usage_authorization' => ['status' => 'confirmed_by_project_owner','reference' => 'owner-confirmed:2026-11-29'],
            'source_locator' => 'https://www.fishbase.se/summary/' . $i,'provenance' => ['asset_url' => 'https://data.source.coop/cboettig/fishbase/fb/v26.06/parquet/species.parquet','sha256' => str_repeat('b', 64),'fetched_at' => '2026-12-03T00:00:00+00:00',
                'source' => ['id' => 'species_fishbase','rights' => 'metadata_only','rights_url' => 'https://fishbaseapi.readme.io/reference/license']]];
        return ['id' => Uuid::uuid5(Uuid::NAMESPACE_URL, 'urn:fishtactix:species:col:' . $colId)->toString(),'scientific_name' => $name,'classification' => $classification,'classification_source_id' => $col,'extinct' => null,'extinction_status' => 'unknown',
            'common_names' => [['language' => 'eng','name' => 'Example / ' . $i,'source_ids' => [$col,$fish]],['language' => 'rus','name' => 'Рыба ' . $i,'source_ids' => [$col]],['language' => 'deu','name' => 'Beispielfisch ' . $i,'source_ids' => [$fish]],['language' => 'ukr','name' => 'Риба ' . $i,'source_ids' => [$col]]],
            'environment' => ['marine' => ['value' => null,'evidence' => []]],'biological_traits' => [['source_field' => 'Length','source_value' => 13.0,'unit' => null,'normalization_status' => 'source_units_require_validation']],
            'source_records' => [$colSource,$fishSource],'conflicts' => [],'review_status' => 'requires_review','eligible_for_index' => false];
    }
    public function sourceSha(): string
    {
        return (string) hash_file('sha256', $this->source);
    }
    public function reportSha(): string
    {
        return (string) hash_file('sha256', $this->report);
    }
    public function __destruct()
    {
        @unlink($this->source);
        @unlink($this->report);
    }
}
