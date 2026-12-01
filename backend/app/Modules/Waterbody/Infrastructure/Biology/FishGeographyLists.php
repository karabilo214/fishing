<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Infrastructure\Biology;

use Illuminate\Support\Facades\File;
use RuntimeException;

/** Geographic admission narrows candidates; direct local evidence bypasses it. */
final class FishGeographyLists
{
    public const string SOURCE = 'fish-geographic-admission';

    public const string POLICY = 'inland-geography/v1';

    /** Immutable release resource shared across instances in one PHP worker.
     * @var array<string,mixed>|null
     */
    private static ?array $data = null;

    /**
     * @param list<array<string,mixed>> $candidates
     * @return array{species:list<array<string,mixed>>,excluded:int,geography:array<string,mixed>}
     */
    public function candidates(array $candidates, string $country, string $kind, ?string $name, float $lat, float $lon): array
    {
        $data = $this->data();
        $countries = $data['countries'];
        $countryList = is_array($countries) ? ($countries[$country] ?? null) : null;
        if (! is_array($countryList) || ! is_array($countryList['species'] ?? null)) {
            return ['species' => [], 'excluded' => count($candidates), 'geography' => ['id' => null, 'scope' => 'unknown', 'reason' => 'country_list_unavailable']];
        }
        $river = $this->river($country, $kind, $name, $lat, $lon);
        $listed = $countryList['species'];
        $riverSpecies = $river['species'] ?? [];
        $riverSpecies = is_array($riverSpecies) ? $riverSpecies : [];
        $countryCode = $countryList['source_country_code'] ?? '';
        $countryCode = is_string($countryCode) ? $countryCode : '';
        $riverSource = $river['source'] ?? [];
        $riverSource = is_array($riverSource) ? $riverSource : [];
        $admitted = [];
        $excluded = 0;
        foreach ($candidates as $candidate) {
            $scientific = $candidate['scientific_name'];
            if (! is_string($scientific) || ! isset($listed[$scientific]) || ($river !== null && ! isset($riverSpecies[$scientific]))) {
                $excluded++;
                continue;
            }
            $admitted[$scientific] = $candidate;
        }
        if ($river !== null) {
            foreach ($riverSpecies as $scientific => $record) {
                if (! is_string($scientific) || ! is_array($record) || ! isset($listed[$scientific])) {
                    continue;
                }
                $taxa = $data['taxa'];
                $taxon = is_array($taxa) && is_array($taxa[$scientific] ?? null) ? $taxa[$scientific] : [];
                $source = $river['source'];
                $source = is_array($source) ? $source : [];
                $admitted[$scientific] = [
                    'scientific_name' => $scientific, 'biological_species_id' => $taxon['biological_species_id'] ?? null,
                    'family' => $taxon['family'] ?? null, 'presence_scope' => 'river_context',
                    'evidence' => [[
                        'url' => $source['url'] ?? null, 'date' => '2020-12-31', 'date_precision' => 'year',
                        'scope' => 'reported_river_population_not_selected_point_presence',
                        'river_list_id' => $river['id'], 'table' => $source['table'] ?? null,
                        'page' => $source['page'] ?? null, 'attribution' => $source['authors'] ?? null,
                        'reported_name' => $record['reported_name'] ?? $scientific,
                        'source_cell' => $record['source_cell'] ?? null, 'reach_scope' => $record['reach_scope'] ?? null,
                        'geographic_scope' => $source['geographic_scope'] ?? null,
                    ]],
                ];
            }
        }
        foreach ($admitted as $scientific => &$candidate) {
            $record = $listed[$scientific];
            $evidence = $candidate['evidence'] ?? [];
            $evidence = is_array($evidence) ? $evidence : [];
            $evidence[] = [
                'url' => 'https://www.fishbase.se/country/CountryChecklist.php?c_code=' . $countryCode,
                'scope' => 'country_context_not_waterbody_presence', 'country_code' => $country,
                'country_record_id' => is_array($record) ? ($record['country_record_id'] ?? null) : null,
                'reference' => is_array($record) ? ($record['reference'] ?? null) : null,
                'attribution' => 'FishBase 26.06',
            ];
            $candidate['evidence'] = $evidence;
        }
        unset($candidate);
        ksort($admitted);

        return ['species' => array_values($admitted), 'excluded' => $excluded, 'geography' => [
            'id' => $river['id'] ?? $country, 'scope' => $river === null ? 'country_and_basin_context' : 'river_context',
            'country_code' => $country, 'river_name' => $river === null ? null : $name,
            'source_url' => $river === null ? 'https://www.fishbase.se/country/CountryChecklist.php?c_code=' . $countryCode : ($riverSource['url'] ?? null),
            'complete_local_inventory' => false,
        ]];
    }

    /** @return array<string,mixed>|null */
    private function river(string $country, string $kind, ?string $name, float $lat, float $lon): ?array
    {
        if ($kind !== 'river' || $name === null || ! is_finite($lat) || ! is_finite($lon)) {
            return null;
        }
        $rivers = $this->data()['rivers'];
        foreach (is_array($rivers) ? $rivers : [] as $river) {
            if (! is_array($river) || ($river['country_code'] ?? null) !== $country || ! is_array($river['aliases'] ?? null) || ! is_array($river['bounds'] ?? null)) {
                continue;
            }
            $aliases = array_map(static fn(mixed $value): string => is_string($value) ? mb_strtolower(trim($value)) : '', $river['aliases']);
            $bounds = $river['bounds'];
            if (in_array(mb_strtolower(trim($name)), $aliases, true) && $lon >= $bounds[0] && $lat >= $bounds[1] && $lon <= $bounds[2] && $lat <= $bounds[3]) {
                /** @var array<string,mixed> $river */
                return $river;
            }
        }

        return null;
    }

    /** @return array<string,mixed> */
    private function data(): array
    {
        if (self::$data !== null) {
            return self::$data;
        }
        $data = json_decode(File::get(resource_path('data/fish_geography.json')), true, flags: JSON_THROW_ON_ERROR);
        if (! is_array($data) || ($data['format'] ?? null) !== 'geographic-fish-admission/v1'
            || ($data['policy'] ?? null) !== self::POLICY
            || ! is_array($data['countries'] ?? null) || ! is_array($data['rivers'] ?? null) || ! is_array($data['taxa'] ?? null)) {
            throw new RuntimeException('Unsupported fish geography lists.');
        }

        /** @var array<string,mixed> $data */
        return self::$data = $data;
    }
}
