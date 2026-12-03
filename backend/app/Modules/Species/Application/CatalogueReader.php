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
    public function __construct(private ConnectionInterface $db, private ImportedDatasetAccess $access, private \App\Shared\Contracts\CatalogueAdmin\PublishedCatalogues $published) {}
    public function release(?string $version = null, bool $guard = true): CatalogueRelease
    {
        if ($guard && !$this->access->allows(TaxonomyDataset::ID)) {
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
    /** @return array<string,mixed> */
    public function curatedMetadata(?string $version = null): array
    {
        $metadata = $this->published->speciesMetadata($version);
        if ($metadata === null) {
            throw ApiException::of($version === null ? ErrorCode::ServiceUnavailable : ErrorCode::NotFound);
        }
        $this->release(is_string($metadata['source_version'] ?? null) ? $metadata['source_version'] : null);
        return $metadata;
    }
    /** @return array<string,mixed> */
    public function curatedPage(string $version, ?string $after): array
    {
        $meta = $this->curatedMetadata($version);
        $page = $this->published->speciesPage($version, $after);
        return ['data' => $page['data'],'meta' => ['version' => $version,'content_sha256' => $version,'count' => $meta['count'],'next_after' => $page['next_after']]];
    }
    /** @return array<string,mixed> */
    public function curatedTaxon(string $id, ?string $version): array
    {
        $metadata = $this->curatedMetadata($version);
        $version = TaxonomyProjection::text($metadata['version']);
        $data = $this->published->speciesTaxon($id, $version);
        if ($data === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }
        return ['data' => $data,'meta' => ['version' => $version,'content_sha256' => $version]];
    }
    public function currentVersion(): string
    {
        $source = $this->release();
        return $this->published->speciesVersion() ?? $source->version;
    }
    public function findScientificName(string $scientificName, string $version): ?TaxonMetadata
    {
        $requestedVersion = $version;
        $version = $this->published->sourceVersion($version) ?? $version;
        $this->release($version);
        $row = $this->db->table('species_catalogue_entries')->where('version', $version)->where('scientific_name', $scientificName)->first();
        return $row === null ? null : $this->taxon($row, $requestedVersion);
    }
    public function find(string $id, ?string $version = null): ?TaxonMetadata
    {
        $requestedVersion = $version ?? $this->currentVersion();
        $release = $this->release($this->published->sourceVersion($requestedVersion) ?? $requestedVersion);
        $version = (string) $release->version;
        $row = $this->db->table('species_catalogue_entries')->where('version', $version)->where('id', $id)->first();
        return $row === null ? null : $this->taxon($row, $requestedVersion);
    }
    /** @return array<string,mixed> */
    public function sourceMetadata(?string $version = null): array
    {
        $release = $this->release($version, false);
        return ['version' => $release->version,'count' => $release->count,'sources' => $release->sources,'published_at' => $release->publishedAt];
    }
    /** @return list<TaxonMetadata> */
    public function sourcePage(string $version, ?string $after, int $limit = 500): array
    {
        $this->release($version, false);
        $query = $this->db->table('species_catalogue_entries')->where('version', $version)->orderBy('id');
        if ($after !== null) {
            $query->where('id', '>', $after);
        }
        return array_map(fn(stdClass $row): TaxonMetadata => $this->taxon($row, $version), array_values($query->limit(max(1, min(500, $limit)))->get()->all()));
    }
    public function sourceFind(string $id, string $version): ?TaxonMetadata
    {
        $this->release($version, false);
        $row = $this->db->table('species_catalogue_entries')->where('version', $version)->where('id', $id)->first();
        return $row === null ? null : $this->taxon($row, $version);
    }
    /**
     * @param list<string> $additionalIds
     * @return list<TaxonMetadata>
     */
    public function searchSource(string $version, string $query, ?string $after, int $limit, array $additionalIds = []): array
    {
        $this->release($version, false);
        $rows = $this->db->table('species_catalogue_entries')->where('version', $version)->orderBy('id');
        if ($after !== null) {
            $rows->where('id', '>', $after);
        }
        if ($query !== '') {
            $rows->where(function (\Illuminate\Database\Query\Builder $builder) use ($query, $additionalIds): void {
                $pattern = '%' . str_replace(['\\','%','_'], ['\\\\','\\%','\\_'], $query) . '%';
                $builder->where('scientific_name', 'ilike', $pattern)->orWhereRaw("(canonical_json::jsonb->'aliases')::text ILIKE ?", [$pattern]);
                if ($additionalIds !== []) {
                    $builder->orWhereIn('id', array_slice($additionalIds, 0, 51));
                }
            });
        }
        return array_map(fn(stdClass $row): TaxonMetadata => $this->taxon($row, $version), array_values($rows->limit(max(1, min(501, $limit)))->get()->all()));
    }
    private function taxon(stdClass $row, string $version): TaxonMetadata
    {
        /** @var array{id:string,scientific_name:string,classification:array{kingdom:?string,phylum:?string,class:?string,order:?string,family:?string,genus:?string},aliases:list<array{language:string,name:string,source_ids:list<string>}>,extinct:?bool,extinction_status:string,source_conflicts:list<array{kind:string,status:string,source_ids:list<string>}>,source_records:list<array<string,?string>>} $data */
        $data = json_decode(TaxonomyProjection::text($row->canonical_json), true, 64, JSON_THROW_ON_ERROR);
        return new TaxonMetadata($data['id'], $data['scientific_name'], $data['classification'], $data['aliases'], $data['extinct'], $data['extinction_status'], $data['source_conflicts'], $data['source_records'], $version);
    }
}
