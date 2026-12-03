<?php

declare(strict_types=1);

namespace App\Modules\Catalogues\Application;

use App\Shared\Contracts\CatalogueAdmin\PublishedCatalogues;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Carbon\CarbonImmutable;
use Illuminate\Database\ConnectionInterface;
use stdClass;

final readonly class PublishedCatalogueReader implements PublishedCatalogues
{
    public function __construct(private ConnectionInterface $db) {}
    public function speciesVersion(): ?string
    {
        return $this->head('species');
    }
    public function head(string $key): ?string
    {
        $version = $this->db->table('catalogue_heads')->where('key', $key)->value('version');
        return is_string($version) ? $version : null;
    }
    public function sourceVersion(string $version): ?string
    {
        $source = $this->db->table('catalogue_publications')->where('version', $version)->where('kind', 'species')->where('sealed', true)->value('source_version');
        return is_string($source) ? $source : null;
    }
    /** @return array<string,mixed>|null */
    public function speciesMetadata(?string $version = null): ?array
    {
        $version ??= $this->speciesVersion();
        if ($version === null) {
            return null;
        }$row = $this->db->table('catalogue_publications')->where('version', $version)->where('kind', 'species')->where('sealed', true)->first();
        if ($row === null) {
            return null;
        }
        $data = self::decode(self::string($row->payload));
        return ['schema_version' => 'species-catalog/v2','version' => $version,'content_sha256' => $version,'digest_algorithm' => 'sha256-canonical-json-lines/v1','published_at' => self::date($row->published_at),'scope' => 'taxonomy_name_aliases_only','page_limit' => 500,...$data];
    }
    /** @return array{data:list<array<string,mixed>>,next_after:?string} */
    public function speciesPage(string $version, ?string $after): array
    {
        $query = $this->db->table('curated_species_entries')->where('version', $version)->orderBy('id');
        if ($after !== null) {
            $query->where('id', '>', $after);
        }$rows = $query->limit(501)->get()->all();
        $more = count($rows) > 500;
        $rows = array_slice($rows, 0, 500);
        $data = array_map(static fn(stdClass $row): array => self::decode(self::string($row->canonical_json)), $rows);
        return ['data' => $data,'next_after' => $more ? self::string($rows[count($rows) - 1]->id) : null];
    }
    /** @return array<string,mixed>|null */
    public function speciesTaxon(string $id, string $version): ?array
    {
        $row = $this->db->table('curated_species_entries')->where('version', $version)->where('id', $id)->first();
        return $row === null ? null : self::decode(self::string($row->canonical_json));
    }
    /** @return array<string,mixed>|null */
    public function categories(?string $version = null): ?array
    {
        $version ??= $this->head('tackle_categories');
        if ($version === null) {
            return null;
        }$row = $this->db->table('catalogue_publications')->where('version', $version)->where('kind', 'tackle_categories')->where('sealed', true)->first();
        return $row === null ? null : ['version' => $version,'published_at' => self::date($row->published_at),...self::decode(self::string($row->payload))];
    }
    /** @return array<string,mixed> */
    public static function decode(string $json): array
    {
        $value = json_decode($json, true, 64, JSON_THROW_ON_ERROR);
        if (!is_array($value)) {
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }/** @var array<string,mixed> $value */return $value;
    }
    public static function string(mixed $value): string
    {
        if (!is_string($value)) {
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }return $value;
    }
    public static function date(mixed $value): string
    {
        return CarbonImmutable::parse(self::string($value))->utc()->format(DATE_ATOM);
    }
}
