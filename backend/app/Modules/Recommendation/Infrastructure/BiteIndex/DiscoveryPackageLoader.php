<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Infrastructure\BiteIndex;

use App\Modules\Recommendation\Domain\BiteIndex\DiscoveryFunction;
use App\Modules\Recommendation\Domain\BiteIndex\DiscoveryPackage;
use App\Modules\Recommendation\Domain\BiteIndex\DiscoveryShape;
use App\Modules\Recommendation\Domain\BiteIndex\NumericInterval;
use InvalidArgumentException;
use stdClass;

/**
 * Loads a `fishtactix.discovery-package/v1` export of the Statistical Discovery Engine.
 *
 * The expected SHA-256 comes from trusted operator configuration, never from the package
 * itself. Only `confirmed` functions are accepted; a confirmed entry listed as experimental,
 * an unconfirmed function, an unsupported shape or a missing licence rejects the package.
 */
final class DiscoveryPackageLoader
{
    public function load(string $json, string $expectedSha256): DiscoveryPackage
    {
        if (preg_match('/^[a-f0-9]{64}$/D', $expectedSha256) !== 1 || ! hash_equals($expectedSha256, hash('sha256', $json))) {
            throw new InvalidArgumentException('Discovery package checksum mismatch.');
        }
        $package = ResearchJson::decode($json);
        $package->expect('format', 'fishtactix.discovery-package/v1');
        $package->expect('index_mapping', null);
        $run = ResearchJson::object($package->value('source_run'));
        $functions = [];
        foreach ($this->optionalList($package, 'functions') as $item) {
            $function = $this->function(ResearchJson::object($item));
            if (isset($functions[$function->id])) {
                throw new InvalidArgumentException('Duplicate discovery function.');
            }
            $functions[$function->id] = $function;
        }
        $experimental = $this->optionalList($package, 'experimental');
        foreach ($experimental as $item) {
            $entry = ResearchJson::object($item);
            $entry->string('id');
            if ($entry->string('status') === 'confirmed') {
                throw new InvalidArgumentException('Confirmed entries cannot be listed as experimental.');
            }
        }

        return new DiscoveryPackage(
            $package->version('package_version'),
            $expectedSha256,
            $run->string('run_id'),
            $run->hash('result_sha256'),
            $run->version('policy_version'),
            array_values($functions),
            count($experimental),
        );
    }

    /** @return list<mixed> */
    private function optionalList(ResearchJson $object, string $field): array
    {
        $value = $object->value($field);
        if (! is_array($value) || ! array_is_list($value)) {
            throw new InvalidArgumentException('Research list required.');
        }

        return $value;
    }

    private function function(ResearchJson $entry): DiscoveryFunction
    {
        $entry->expect('status', 'confirmed');
        $entry->expect('link', 'log');
        $entry->expect('effect', 'rate_multiplier');
        $shape = DiscoveryShape::tryFrom($entry->string('shape')) ?? throw new InvalidArgumentException('Unsupported discovery shape.');
        $entry->expect('formula', $shape->formula());
        $level = $entry->number('ci_level');
        if ($level <= 0.0 || $level >= 1.0) {
            throw new InvalidArgumentException('Confidence level must be within (0, 1).');
        }
        $factor = ResearchJson::object($entry->value('factor'));
        $applicability = ResearchJson::object($entry->value('applicability'));
        $evidence = ResearchJson::object($entry->value('evidence'));
        $evidence->string('licence');
        $evidence->string('citation');
        foreach ($evidence->list('datasets') as $dataset) {
            if (! is_string($dataset) || $dataset === '') {
                throw new InvalidArgumentException('Evidence dataset identifiers required.');
            }
        }
        $countries = $this->strings($applicability, 'countries');
        foreach ($countries as $country) {
            if (preg_match('/^[A-Z]{2}$/D', $country) !== 1) {
                throw new InvalidArgumentException('Country scope required.');
            }
        }
        $months = [];
        foreach ($applicability->list('months') as $month) {
            if (! is_int($month) || $month < 1 || $month > 12 || in_array($month, $months, true)) {
                throw new InvalidArgumentException('Distinct calendar months required.');
            }
            $months[] = $month;
        }
        $applicability->string('effort_unit');
        $this->parameters($entry, $shape);
        $typical = ResearchJson::object($entry->value('typical'));
        $typical->string('basis');
        $byMonth = [];
        $rawByMonth = $typical->value('by_month');
        if (! $rawByMonth instanceof stdClass) {
            throw new InvalidArgumentException('Typical values by calendar month required.');
        }
        // JSON object keys "1".."12" become integer property names in PHP.
        foreach (get_object_vars($rawByMonth) as $month => $value) {
            if (preg_match('/^(?:[1-9]|1[0-2])$/D', (string) $month) !== 1 || (! is_int($value) && ! is_float($value))) {
                throw new InvalidArgumentException('Typical values by calendar month required.');
            }
            $byMonth[(int) $month] = (float) $value;
        }

        return new DiscoveryFunction(
            $entry->string('id'),
            $entry->string('scientific_name'),
            $factor->string('name'),
            $shape,
            $entry->number('coefficient'),
            $this->interval($entry, 'confidence_interval'),
            $entry->number('reference'),
            $this->interval($applicability, 'factor_range'),
            $countries,
            $this->strings($applicability, 'methods'),
            $months,
            $typical->number('value'),
            $byMonth,
        );
    }

    private function parameters(ResearchJson $entry, DiscoveryShape $shape): void
    {
        if ($shape !== DiscoveryShape::Gaussian) {
            $entry->expect('parameters', null);

            return;
        }
        $parameters = ResearchJson::object($entry->value('parameters'));
        $sigma = $parameters->number('sigma');
        $optimum = $parameters->number('optimum');
        $coefficient = $entry->number('coefficient');
        if ($sigma <= 0.0 || abs($optimum - $entry->number('reference')) > 1e-9 * max(1.0, abs($optimum)) || abs(-1.0 / (2.0 * $sigma ** 2) - $coefficient) > 1e-6 * abs($coefficient)) {
            throw new InvalidArgumentException('Gaussian parameters inconsistent with the function.');
        }
    }

    /** @return list<string> */
    private function strings(ResearchJson $object, string $field): array
    {
        $values = [];
        foreach ($object->list($field) as $value) {
            if (! is_string($value) || $value === '' || in_array($value, $values, true)) {
                throw new InvalidArgumentException('Distinct non-empty strings required.');
            }
            $values[] = $value;
        }

        return $values;
    }

    private function interval(ResearchJson $object, string $field): NumericInterval
    {
        $bounds = $object->list($field);
        if (count($bounds) !== 2 || (! is_int($bounds[0]) && ! is_float($bounds[0])) || (! is_int($bounds[1]) && ! is_float($bounds[1]))) {
            throw new InvalidArgumentException('Numeric bounds required.');
        }

        return new NumericInterval((float) $bounds[0], (float) $bounds[1]);
    }
}
