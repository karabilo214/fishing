<?php

declare(strict_types=1);

namespace App\Modules\Catalogues\Application;

use App\Modules\Catalogues\Domain\EditorialPayloads;
use App\Shared\Contracts\CatalogueAdmin\CatalogueAdministration;
use App\Shared\Contracts\CatalogueAdmin\TackleCatalogueSource;
use App\Shared\Contracts\Species\SpeciesCatalogue;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Illuminate\Database\ConnectionInterface;

final readonly class Administration implements CatalogueAdministration
{
    public function __construct(private ConnectionInterface $db, private SpeciesCatalogue $source, private TackleCatalogueSource $tackle, private PublishedCatalogueReader $published, private CatalogueDrafts $draftsService, private CataloguePublisher $publisher) {}
    public function metadata(): array
    {
        try {
            $source = $this->source->sourceMetadata()['version'];
        } catch (ApiException $e) {
            if (!in_array($e->errorCode, [ErrorCode::ServiceUnavailable->value,ErrorCode::NotFound->value], true)) {
                throw $e;
            }$source = null;
        }
        return ['data' => ['languages' => EditorialPayloads::LANGUAGES,'source_version' => $source,'species_active_version' => $this->published->speciesVersion(),'categories_active_version' => $this->published->head('tackle_categories'),'category_ids' => EditorialPayloads::CATEGORIES,'length_types' => ['TL','FL','SL'],'source_length_units' => ['cm','m'],'source_mass_units' => ['g','kg'],'page_limit' => 50]];
    }
    public function species(array $filters): array
    {
        $source = $this->source->sourceMetadata(is_string($filters['source_version'] ?? null) ? $filters['source_version'] : null);
        $version = PublishedCatalogueReader::string($source['version']);
        $active = $this->published->speciesVersion();
        if ($active !== null && $this->published->sourceVersion($active) !== $version) {
            $active = null;
        }
        $q = is_string($filters['q'] ?? null) ? $filters['q'] : '';
        $after = is_string($filters['after'] ?? null) ? $filters['after'] : null;
        $limit = is_int($filters['limit'] ?? null) ? $filters['limit'] : 50;
        $ids = [];
        if ($active !== null && $q !== '') {
            $query = $this->db->table('curated_species_overlays')->where('version', $active)->whereRaw("(payload->'names')::text ILIKE ?", ['%' . str_replace(['\\','%','_'], ['\\\\','\\%','\\_'], $q) . '%'])->orderBy('id');
            if ($after !== null) {
                $query->where('id', '>', $after);
            }
            foreach ($query->limit($limit + 1)->pluck('id') as $id) {
                $ids[] = PublishedCatalogueReader::string($id);
            }
        }
        $taxa = $this->source->searchSource($version, $q, $after, $limit + 1, $ids);
        $more = count($taxa) > $limit;
        $taxa = array_slice($taxa, 0, $limit);
        $data = [];
        foreach ($taxa as $taxon) {
            $data[] = $this->entry($taxon->data(), $version, $active);
        }
        return ['data' => $data,'meta' => ['next_after' => $more ? $taxa[count($taxa) - 1]->id : null,'limit' => $limit,'source_version' => $version,'editorial_version' => $active]];
    }
    public function speciesDetail(string $id, ?string $sourceVersion = null): array
    {
        $version = PublishedCatalogueReader::string($this->source->sourceMetadata($sourceVersion)['version']);
        $taxon = $this->source->sourceFind($id, $version);
        if ($taxon === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }$active = $this->published->speciesVersion();
        if ($active !== null && $this->published->sourceVersion($active) !== $version) {
            $active = null;
        }
        return ['data' => $this->entry($taxon->data(), $version, $active)];
    }
    /**
     * @param array<string,mixed> $data
     * @return array<string,mixed>
     */
    private function entry(array $data, string $source, ?string $active): array
    {
        $editorial = CataloguePublisher::emptyEditorial();
        if ($active !== null && is_string($data['id'] ?? null)) {
            $taxon = $this->published->speciesTaxon($data['id'], $active);
            if (is_array($taxon['editorial'] ?? null)) {
                $editorial = $taxon['editorial'];
            }
        }
        return [...$data,'source_version' => $source,'editorial' => $editorial,'editorial_version' => $active];
    }
    public function drafts(array $filters): array
    {
        $query = $this->db->table('catalogue_drafts')->orderBy('id');
        if (is_string($filters['kind'] ?? null)) {
            $query->where('kind', $filters['kind']);
        }if (is_string($filters['after'] ?? null)) {
            $query->where('id', '>', $filters['after']);
        }$limit = is_int($filters['limit'] ?? null) ? $filters['limit'] : 50;
        $rows = $query->limit($limit + 1)->get()->all();
        $more = count($rows) > $limit;
        $rows = array_slice($rows, 0, $limit);
        return ['data' => array_map(CatalogueDrafts::data(...), $rows),'meta' => ['next_after' => $more ? PublishedCatalogueReader::string($rows[count($rows) - 1]->id) : null,'limit' => $limit]];
    }
    public function draft(string $id): array
    {
        return ['data' => $this->draftsService->get($id)];
    }
    public function create(string $kind, ?string $scopeId, ?string $sourceVersion, ?string $baseActive, array $payload, string $reason): array
    {
        return ['data' => $this->draftsService->create($kind, $scopeId, $sourceVersion, $baseActive, $payload, $reason)];
    }
    public function update(string $id, int $baseVersion, array $payload, string $reason): array
    {
        return ['data' => $this->draftsService->update($id, $baseVersion, $payload, $reason)];
    }
    public function publish(string $id, int $baseVersion, ?string $baseActive, string $reason): array
    {
        return ['data' => $this->publisher->publish($id, $baseVersion, $baseActive, $reason)];
    }
    public function categories(): array
    {
        $base = $this->tackle->get();
        $published = $this->published->categories();
        $categories = $published['categories'] ?? array_map(static fn(array $row, int $position): array => [...$row,'position' => $position], $base['data'], array_keys($base['data']));
        return ['data' => ['version' => $published['version'] ?? null,'categories' => $categories,'fields' => $base['fields']]];
    }
    public function models(array $filters, ?string $id = null): array
    {
        $query = $this->db->table('catalogue_publications')->where('kind', 'measurement_model')->where('sealed', true)->orderBy('scope_id')->orderBy('version');
        if ($id !== null) {
            $query->where('scope_id', $id);
        } else {
            $query->whereIn('version', $this->db->table('catalogue_heads')->where('key', 'like', 'measurement_model:%')->select('version'));
        }
        if (is_string($filters['after'] ?? null)) {
            $query->where($id === null ? 'scope_id' : 'version', '>', $filters['after']);
        }$limit = is_int($filters['limit'] ?? null) ? $filters['limit'] : 50;
        $rows = $query->limit($limit + 1)->get()->all();
        $more = count($rows) > $limit;
        $rows = array_slice($rows, 0, $limit);
        $data = [];
        /** @var array<string,?string> $names */
        $names = [];
        foreach ($rows as $row) {
            $record = PublishedCatalogueReader::decode(PublishedCatalogueReader::string($row->payload));
            $payload = EditorialPayloads::object($record['payload'] ?? null);
            $speciesId = $payload['species_id'] ?? null;
            $source = $row->source_version;
            $name = null;
            if (is_string($speciesId) && is_string($source)) {
                $key = $source . ':' . $speciesId;
                if (!array_key_exists($key, $names)) {
                    try {
                        $names[$key] = $this->source->sourceFind($speciesId, $source)?->scientificName;
                    } catch (ApiException $error) {
                        if (!in_array($error->errorCode, [ErrorCode::NotFound->value,ErrorCode::ServiceUnavailable->value], true)) {
                            throw $error;
                        }
                        $names[$key] = null;
                    }
                }
                $name = $names[$key];
            }
            $data[] = [...$record,'species_scientific_name' => $name,'published_version' => $row->version,'published_at' => PublishedCatalogueReader::date($row->published_at)];
        }
        return ['data' => $data,'meta' => ['next_after' => $more ? PublishedCatalogueReader::string($id === null ? $rows[count($rows) - 1]->scope_id : $rows[count($rows) - 1]->version) : null,'limit' => $limit]];
    }
}
