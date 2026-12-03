<?php

declare(strict_types=1);

namespace App\Modules\Species\Application;

use App\Modules\Species\Domain\CatalogueRelease;
use App\Modules\Species\Domain\TaxonomyProjection;
use App\Modules\Species\Infrastructure\Import\TaxonomyDataset;
use App\Shared\Contracts\Providers\ImportedDatasetAccess;
use App\Shared\Contracts\Species\SpeciesCatalogue;
use App\Shared\Contracts\Species\TaxonMetadata;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Illuminate\Database\ConnectionInterface;
use stdClass;

final readonly class CatalogueReader implements SpeciesCatalogue
{
    public const int PAGE_LIMIT = 500;
    public function __construct(private ConnectionInterface $db, private ImportedDatasetAccess $access) {}
    public function release(?string $version = null): CatalogueRelease
    {
        if (!$this->access->allows(TaxonomyDataset::ID)) {
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }
        if ($version === null) {
            $version = $this->db->table('species_catalogue_control')->where('id', 1)->value('active_version');
            if (!is_string($version)) {
                throw ApiException::of(ErrorCode::ServiceUnavailable);
            }
        }
        $row = $this->db->table('species_catalogue_releases')->where('version', $version)->where('sealed', true)->first();
        if ($row === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }
        /** @var stdClass&object{version:string,count:int,canonical_bytes:int,canonical_gzip_bytes:int,published_at:string,sources:string} $row */
        /** @var list<array<string,?string>> $sources */$sources = json_decode($row->sources, true, 64, JSON_THROW_ON_ERROR);
        return new CatalogueRelease($row->version, $row->count, $row->canonical_bytes, $row->canonical_gzip_bytes, $row->published_at, $sources);
    }
    /**
     * @return array{data:list<TaxonMetadata>,version:string,count:int,next_after:?string} */
    public function page(string $version, ?string $after): array
    {
        $release = $this->release($version);
        $query = $this->db->table('species_catalogue_entries')->where('version', $version)->orderBy('id');
        if ($after !== null) {
            $query->where('id', '>', $after);
        }
        $rows = $query->limit(self::PAGE_LIMIT + 1)->get()->all();
        $more = count($rows) > self::PAGE_LIMIT;
        $rows = array_slice($rows, 0, self::PAGE_LIMIT);
        $taxa = array_map(fn(stdClass $row): TaxonMetadata => $this->taxon($row, $version), $rows);
        return ['data' => $taxa,'version' => $version,'count' => (int) $release->count,'next_after' => $more ? ($taxa[array_key_last($taxa) ?? 0]->id ?? null) : null];
    }
    public function currentVersion(): string
    {
        return $this->release()->version;
    }
    public function findScientificName(string $scientificName, string $version): ?TaxonMetadata
    {
        $this->release($version);
        $row = $this->db->table('species_catalogue_entries')->where('version', $version)->where('scientific_name', $scientificName)->first();
        return $row === null ? null : $this->taxon($row, $version);
    }
    public function find(string $id, ?string $version = null): ?TaxonMetadata
    {
        $release = $this->release($version);
        $version = (string) $release->version;
        $row = $this->db->table('species_catalogue_entries')->where('version', $version)->where('id', $id)->first();
        return $row === null ? null : $this->taxon($row, $version);
    }
    private function taxon(stdClass $row, string $version): TaxonMetadata
    {
        /** @var array{id:string,scientific_name:string,classification:array{kingdom:?string,phylum:?string,class:?string,order:?string,family:?string,genus:?string},aliases:list<array{language:string,name:string,source_ids:list<string>}>,extinct:?bool,extinction_status:string,source_conflicts:list<array{kind:string,status:string,source_ids:list<string>}>,source_records:list<array<string,?string>>} $data */
        $data = json_decode(TaxonomyProjection::text($row->canonical_json), true, 64, JSON_THROW_ON_ERROR);
        return new TaxonMetadata($data['id'], $data['scientific_name'], $data['classification'], $data['aliases'], $data['extinct'], $data['extinction_status'], $data['source_conflicts'], $data['source_records'], $version);
    }
}
