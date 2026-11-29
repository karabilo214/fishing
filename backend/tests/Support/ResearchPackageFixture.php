<?php

declare(strict_types=1);

namespace Tests\Support;

final class ResearchPackageFixture
{
    /** @return array{pack: array<string, mixed>, registry: array<string, mixed>} */
    public static function data(): array
    {
        return [
            'pack' => [
                'format' => 'fishtactix.candidate-sandbox/v1', 'version' => '0.1.0', 'registry_version' => '0.1.0',
                'eligible_for_index' => false, 'index' => null, 'signal_cap' => 1,
                'gain_status' => 'explicit_sensitivity_assumption_not_empirical_index_weight',
                'rules' => [[
                    'id' => 'synthetic-density',
                    'conditions' => array_map(static fn(string $field, string $value): array => ['field' => $field, 'operator' => 'eq', 'value' => $value], array_keys(self::scope()), array_values(self::scope())),
                    'signal' => ['mode' => 'log_ratio', 'field' => 'density_per_m2', 'range' => [0.1, 2], 'reference' => 1, 'coefficient' => 0.5, 'coefficient_sensitivity_range' => [0.4, 0.6], 'unit' => 'log_expected_catch_relative_to_training_reference'],
                    'limitations' => ['Synthetic test only.'],
                ]],
            ],
            'registry' => [
                'format' => 'fishtactix.evidence-registry/v1', 'version' => '0.1.0', 'plan_sha256' => str_repeat('0', 64), 'eligible_for_index' => false,
                'sources' => ['study.json' => ['report_sha256' => str_repeat('a', 64), 'dataset_doi' => null]],
                'entries' => [[
                    'id' => 'synthetic-density', 'species_id' => self::scope()['species_id'],
                    'scientific_name' => 'Esox lucius', 'factor' => 'density', 'outcome' => 'angling_catch_rate',
                    'direction' => 'increase', 'disposition' => 'contextual_candidate', 'scope' => ['country' => 'FI'],
                    'conclusion' => 'Synthetic test.', 'limitations' => ['Not a real empirical estimate.'], 'next_requirement' => 'Never release this fixture.',
                    'eligible_for_index' => false, 'index_delta' => null,
                    'evidence' => [['artifact' => 'study.json', 'selector' => ['metric'], 'value' => 0.5]],
                ]],
            ],
        ];
    }

    /** @return array<string, string> */
    public static function scope(): array
    {
        return ['species_id' => '43f63685-68c0-5df2-9a77-e56d42d82765', 'country' => 'FI', 'method' => 'survey_angling', 'evidence_context' => 'synthetic-test', 'water_type' => 'freshwater_lake'];
    }

    /**
     * @param array{pack: array<string, mixed>, registry: array<string, mixed>} $data
     * @return array{pack: string, registry: string, pin: string}
     */
    public static function encode(array $data): array
    {
        $registry = json_encode($data['registry'], JSON_THROW_ON_ERROR);
        $data['pack']['registry_sha256'] = hash('sha256', $registry);
        $pack = json_encode($data['pack'], JSON_THROW_ON_ERROR);

        return ['pack' => $pack, 'registry' => $registry, 'pin' => hash('sha256', $pack)];
    }
}
