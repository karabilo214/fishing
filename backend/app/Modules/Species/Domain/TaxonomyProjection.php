<?php

declare(strict_types=1);

namespace App\Modules\Species\Domain;

use DateTimeImmutable;
use Exception;
use InvalidArgumentException;
use Ramsey\Uuid\Uuid;

/** Explicit projection: source research flags never approve traits, habitat, index or measurement models. */
final class TaxonomyProjection
{
    private const array LANGUAGES = ['en' => 'en','eng' => 'en','de' => 'de','deu' => 'de','ru' => 'ru','rus' => 'ru','uk' => 'uk','ukr' => 'uk'];
    /** @param array<string,mixed> $raw
     * @return array<string,mixed> */
    public function project(array $raw): array
    {
        $id = self::text($raw['id'] ?? null);
        $scientific = self::text($raw['scientific_name'] ?? null);
        if (!array_key_exists('extinct', $raw) || (($raw['extinct'] ?? null) !== null && $raw['extinct'] !== false)) {
            self::invalid();
        }
        $extinct = $raw['extinct'] ?? null;
        if (($raw['extinction_status'] ?? null) !== ($extinct === false ? 'reported_extant' : 'unknown')) {
            self::invalid();
        }
        $sourceRows = self::objects($raw['source_records'] ?? null);
        $sources = [];
        $base = null;
        foreach ($sourceRows as $row) {
            $record = $this->source($row);
            if ($record['provider'] === 'col') {
                if ($base !== null || $record['taxonomic_status'] !== 'accepted' || ($row['scientific_name'] ?? null) !== $scientific || ($row['extinct'] ?? null) === true) {
                    self::invalid();
                }
                $base = $row;
                $providerId = substr(self::text($record['id']), strrpos(self::text($record['id']), ':') + 1);
                if (Uuid::uuid5(Uuid::NAMESPACE_URL, 'urn:fishtactix:species:col:' . $providerId)->toString() !== $id || $record['accepted_provider_id'] !== $providerId) {
                    self::invalid();
                }
            } elseif (($row['scientific_name'] ?? null) !== $scientific || ($row['extinct'] ?? null) === true) {
                self::invalid();
            }
            if (isset($sources[self::text($record['id'])])) {
                self::invalid();
            }
            $sources[self::text($record['id'])] = $record;
        }
        if ($base === null || count($sources) > 2 || ($raw['classification_source_id'] ?? null) !== ($base['taxon_id'] ?? null)) {
            self::invalid();
        }
        if ($extinct !== (($base['extinct'] ?? null) === false ? false : null)) {
            self::invalid();
        }
        ksort($sources, SORT_STRING);
        $classification = [];
        $rawClass = self::object($raw['classification'] ?? null);
        $baseClass = self::object($base['classification'] ?? null);
        foreach (['kingdom','phylum','class','order','family','genus'] as $rank) {
            if (!array_key_exists($rank, $rawClass) || ($rawClass[$rank] ?? null) !== ($baseClass[$rank] ?? null)) {
                self::invalid();
            }
            $classification[$rank] = self::nullable($rawClass[$rank]);
        }
        $aliases = [];
        foreach (self::objects($raw['common_names'] ?? null) as $name) {
            $language = $name['language'] ?? null;
            $refs = self::strings($name['source_ids'] ?? null);
            if ($refs === [] || array_diff($refs, array_keys($sources)) !== []) {
                self::invalid();
            }
            if (!is_string($language) || !isset(self::LANGUAGES[$language])) {
                continue;
            }
            sort($refs, SORT_STRING);
            $alias = ['language' => self::LANGUAGES[$language],'name' => self::text($name['name'] ?? null),'source_ids' => array_values(array_unique($refs))];
            $aliases[CanonicalJson::encode($alias)] = $alias;
        }
        ksort($aliases, SORT_STRING);
        $conflicts = self::strings($raw['conflicts'] ?? null);
        foreach ($conflicts as $conflict) {
            if (!in_array($conflict, ['environment.freshwater','environment.marine','environment.brackish'], true)) {
                self::invalid();
            }
        }
        return ['id' => $id,'scientific_name' => $scientific,'classification' => $classification,'aliases' => array_values($aliases),'extinct' => $extinct,'extinction_status' => $extinct === false ? 'reported_extant' : 'unknown',
            'source_conflicts' => $conflicts === [] ? [] : [['kind' => 'source_metadata_disagreement','status' => 'unresolved','source_ids' => array_keys($sources)]],'source_records' => array_values($sources)];
    }
    /** @param array<string,mixed> $row
     * @return array<string,?string> */
    private function source(array $row): array
    {
        $provider = self::text($row['provider'] ?? null);
        if (!in_array($provider, ['col','fishbase'], true)) {
            self::invalid();
        }
        $provenance = self::object($row['provenance'] ?? null);
        $meta = self::object($provenance['source'] ?? null);
        $authorization = isset($row['usage_authorization']) ? self::object($row['usage_authorization']) : [];
        $record = ['id' => self::text($row['taxon_id'] ?? null),'source_id' => self::text($row['source_id'] ?? null),'provider' => $provider,'provider_version' => self::text($row['provider_version'] ?? null),
            'taxonomic_status' => self::text($row['taxonomic_status'] ?? null),'accepted_name' => self::nullable($row['accepted_name'] ?? null),'accepted_provider_id' => self::nullable($row['accepted_provider_id'] ?? null),
            'source_locator' => self::url($row['source_locator'] ?? null),'asset_url' => self::url($provenance['asset_url'] ?? null),'asset_sha256' => self::text($provenance['sha256'] ?? null),
            'fetched_at' => self::text($provenance['fetched_at'] ?? null),'source_review_status' => self::text($row['review_status'] ?? null),'license' => self::nullable($meta['license'] ?? null),
            'rights' => self::text($meta['rights'] ?? null),'rights_url' => self::url($meta['rights_url'] ?? null),'attribution' => self::nullable($meta['attribution'] ?? null),'doi' => self::nullable($meta['doi'] ?? null),
            'dataset_title' => self::nullable($row['dataset_title'] ?? null),'dataset_version' => self::nullable($meta['version'] ?? null),'rights_review' => self::text($row['rights_review'] ?? null),
            'permission_status' => self::nullable($authorization['status'] ?? null),'permission_reference' => self::nullable($authorization['reference'] ?? null)];
        if (($meta['id'] ?? null) !== $record['source_id']) {
            self::invalid();
        }
        if (preg_match('/^[a-f0-9]{64}$/D', self::text($record['asset_sha256'])) !== 1 || preg_match('/(?:Z|[+-]\d{2}:\d{2})$/D', self::text($record['fetched_at'])) !== 1) {
            self::invalid();
        }
        try {
            new DateTimeImmutable(self::text($record['fetched_at']));
        } catch (Exception) {
            self::invalid();
        }
        if ($provider === 'col') {
            if (!str_starts_with(self::text($record['id']), 'col:' . self::text($record['provider_version']) . ':') || $record['rights'] !== 'open_license' || !in_array(strtolower(self::text($record['license'])), ['cc by','cc0'], true) || $record['attribution'] === null) {
                self::invalid();
            }
        } elseif (!str_starts_with(self::text($record['id']), 'fishbase:') || $record['permission_status'] !== 'confirmed_by_project_owner' || $record['permission_reference'] !== 'owner-confirmed:2026-11-29') {
            self::invalid();
        }
        return $record;
    }
    /** @param array<string,?string> $source
     * @return array<string,?string> */
    public static function header(array $source): array
    {
        return ['id' => self::text($source['source_id']),...array_intersect_key($source, array_flip(['provider','provider_version','license','rights','rights_url','attribution','doi','dataset_title','dataset_version','rights_review','permission_status','permission_reference']))];
    }
    public static function text(mixed $value): string
    {
        if (!is_string($value) || $value === '' || strlen($value) > 65536 || !mb_check_encoding($value, 'UTF-8') || str_contains($value, "\0")) {
            self::invalid();
        }
        return $value;
    }
    public static function nullable(mixed $value): ?string
    {
        return $value === null ? null : self::text($value);
    }
    /**
     * @return array<string,mixed> */
    public static function object(mixed $value): array
    {
        if (!is_array($value) || array_is_list($value) && $value !== []) {
            self::invalid();
        }
        /** @var array<string,mixed> $value */return $value;
    }
    /**
     * @return list<array<string,mixed>> */
    public static function objects(mixed $value): array
    {
        if (!is_array($value) || !array_is_list($value)) {
            self::invalid();
        }
        return array_map(self::object(...), $value);
    }
    /**
     * @return list<string> */
    public static function strings(mixed $value): array
    {
        if (!is_array($value) || !array_is_list($value)) {
            self::invalid();
        }
        return array_map(self::text(...), $value);
    }
    private static function url(mixed $value): string
    {
        $url = self::text($value);
        $parts = parse_url($url);
        if ($parts === false || ($parts['scheme'] ?? null) !== 'https' || isset($parts['user']) || isset($parts['pass']) || isset($parts['port']) || isset($parts['fragment']) || !in_array($parts['host'] ?? null, ['api.checklistbank.org','www.fishbase.se','data.source.coop','creativecommons.org','fishbaseapi.readme.io'], true)) {
            self::invalid();
        }
        return $url;
    }
    public static function invalid(): never
    {
        throw new InvalidArgumentException('Invalid taxonomy snapshot.');
    }
}
