<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Infrastructure\BiteIndex;

use App\Modules\Recommendation\Domain\BiteIndex\Condition;
use App\Modules\Recommendation\Domain\BiteIndex\EvidenceReference;
use App\Modules\Recommendation\Domain\BiteIndex\NumericInterval;
use App\Modules\Recommendation\Domain\BiteIndex\ResearchCandidate;
use App\Modules\Recommendation\Domain\BiteIndex\ResearchCandidatePack;
use App\Modules\Recommendation\Domain\BiteIndex\ResearchSignal;
use InvalidArgumentException;

final class ResearchCandidatePackLoader
{
    public function load(string $packJson, string $registryJson, string $expectedPackSha256): ResearchCandidatePack
    {
        if (preg_match('/^[a-f0-9]{64}$/D', $expectedPackSha256) !== 1 || ! hash_equals($expectedPackSha256, hash('sha256', $packJson))) {
            throw new InvalidArgumentException('Research package checksum mismatch.');
        }
        $pack = ResearchJson::decode($packJson);
        $registry = ResearchJson::decode($registryJson);
        $pack->expect('format', 'fishtactix.candidate-sandbox/v1');
        $registry->expect('format', 'fishtactix.evidence-registry/v1');
        $pack->expect('eligible_for_index', false);
        $pack->expect('index', null);
        $registry->expect('eligible_for_index', false);
        $pack->expect('gain_status', 'explicit_sensitivity_assumption_not_empirical_index_weight');
        if ($pack->number('signal_cap') !== 1.0 || $pack->version('registry_version') !== $registry->version('version') || ! hash_equals($pack->hash('registry_sha256'), hash('sha256', $registryJson))) {
            throw new InvalidArgumentException('Research registry revision mismatch.');
        }
        $registry->hash('plan_sha256');
        $entries = [];
        foreach ($registry->list('entries') as $item) {
            $entry = ResearchJson::object($item);
            $id = $entry->string('id');
            if (isset($entries[$id])) {
                throw new InvalidArgumentException('Duplicate registry identity.');
            }
            $entries[$id] = $entry;
        }
        $sources = ResearchJson::object($registry->value('sources'))->fields();
        $candidates = [];
        foreach ($pack->list('rules') as $item) {
            $rule = ResearchJson::object($item);
            $id = $rule->string('id');
            foreach (['eligible_for_index' => false, 'index_delta' => null] as $field => $expected) {
                if (array_key_exists($field, $rule->fields())) {
                    $rule->expect($field, $expected);
                }
            }
            if (isset($candidates[$id]) || ! isset($entries[$id])) {
                throw new InvalidArgumentException('Duplicate or unknown research rule.');
            }
            $entry = $entries[$id];
            $entry->expect('disposition', 'contextual_candidate');
            $entry->expect('eligible_for_index', false);
            $entry->expect('index_delta', null);
            foreach (['scientific_name', 'factor', 'outcome', 'conclusion', 'next_requirement'] as $field) {
                $entry->string($field);
            }
            foreach ($entry->list('limitations') as $limitation) {
                if (! is_string($limitation) || $limitation === '') {
                    throw new InvalidArgumentException('Reviewed limitations required.');
                }
            }
            $species = $entry->string('species_id');
            if (preg_match('/^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/D', $species) !== 1) {
                throw new InvalidArgumentException('Research species UUID required.');
            }
            $conditions = [];
            $guards = [];
            foreach ($rule->list('conditions') as $condition) {
                $definition = ResearchJson::object($condition);
                $conditions[] = $this->condition($definition);
                if ($definition->string('operator') === 'eq') {
                    $field = $definition->string('field');
                    if (isset($guards[$field])) {
                        throw new InvalidArgumentException('Duplicate scope guard.');
                    }
                    $guards[$field] = ResearchJson::scalar($definition->value('value'));
                }
            }
            $country = ResearchJson::object($entry->value('scope'))->string('country');
            if (preg_match('/^[A-Z]{2}$/D', $country) !== 1) {
                throw new InvalidArgumentException('Country scope required.');
            }
            if (($guards['species_id'] ?? null) !== $species || ($guards['country'] ?? null) !== $country || ! is_string($guards['evidence_context'] ?? null) || $guards['evidence_context'] === '' || ! is_string($guards['method'] ?? null) || $guards['method'] === '' || ! is_string($guards['water_type'] ?? null) || $guards['water_type'] === '') {
                throw new InvalidArgumentException('Missing or inconsistent research scope guards.');
            }
            foreach ($rule->list('limitations') as $limitation) {
                if (! is_string($limitation) || $limitation === '') {
                    throw new InvalidArgumentException('Research limitations required.');
                }
            }
            $references = [];
            foreach ($entry->list('evidence') as $evidence) {
                $name = ResearchJson::object($evidence)->string('artifact');
                $source = ResearchJson::object($sources[$name] ?? null);
                $doi = $source->value('dataset_doi');
                if ($doi !== null && (! is_string($doi) || $doi === '')) {
                    throw new InvalidArgumentException('Invalid dataset reference.');
                }
                $references[$name] = new EvidenceReference($name, $source->hash('report_sha256'), $doi);
            }
            ksort($references);
            $signal = $this->signal(ResearchJson::object($rule->value('signal')), $entry->string('direction'));
            $candidates[$id] = new ResearchCandidate($id, $conditions, $signal, array_values($references));
        }

        return new ResearchCandidatePack($pack->version('version'), $registry->version('version'), $expectedPackSha256, hash('sha256', $registryJson), array_values($candidates));
    }

    private function condition(ResearchJson $definition): Condition
    {
        $field = $definition->string('field');

        return match ($definition->string('operator')) {
            'eq' => Condition::equals($field, ResearchJson::scalar($definition->value('value'))),
            'in' => Condition::oneOf($field, $definition->list('value')),
            'between' => $this->rangeCondition($field, $definition),
            default => throw new InvalidArgumentException('Unsupported research operator.'),
        };
    }

    private function rangeCondition(string $field, ResearchJson $definition): Condition
    {
        $interval = $this->interval($definition, 'value');

        return Condition::between($field, $interval->minimum, $interval->maximum);
    }

    private function interval(ResearchJson $definition, string $field): NumericInterval
    {
        $bounds = $definition->list($field);
        if (count($bounds) !== 2 || (! is_int($bounds[0]) && ! is_float($bounds[0])) || (! is_int($bounds[1]) && ! is_float($bounds[1]))) {
            throw new InvalidArgumentException('Numeric research bounds required.');
        }

        return new NumericInterval((float) $bounds[0], (float) $bounds[1]);
    }

    private function signal(ResearchJson $definition, string $direction): ResearchSignal
    {
        if (! in_array($direction, ['increase', 'decrease'], true)) {
            throw new InvalidArgumentException('Observed research direction required.');
        }
        $mode = $definition->string('mode');
        if ($mode === 'direction_only') {
            $definition->expect('direction', $direction);
            $definition->expect('unit', 'direction_only');

            return ResearchSignal::directionOnly($direction === 'increase');
        }
        $definition->expect('unit', 'log_expected_catch_relative_to_training_reference');
        $coefficient = $definition->number('coefficient');
        if (($direction === 'increase' && $coefficient <= 0) || ($direction === 'decrease' && $coefficient >= 0)) {
            throw new InvalidArgumentException('Research signal contradicts reviewed direction.');
        }
        $bounds = $this->interval($definition, 'range');
        $coefficients = $this->interval($definition, 'coefficient_sensitivity_range');
        $field = $definition->string('field');
        $reference = $definition->number('reference');

        return match ($mode) {
            'linear' => ResearchSignal::linear($field, $bounds, $reference, $coefficients),
            'log_ratio' => ResearchSignal::logRatio($field, $bounds, $reference, $coefficients),
            default => throw new InvalidArgumentException('Unsupported research signal.'),
        };
    }
}
