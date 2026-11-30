<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

/**
 * Deterministic bite activity index from confirmed discovery functions (ADR-0012, ADR-0013).
 *
 * r = μ / μ_typ is the product, over applicable functions of the species, of the multiplier
 * at the facts divided by the multiplier at the typical value for the month. A factor that is
 * unknown or outside its validated domain contributes no deviation from typical and lowers
 * completeness; it is never filled in. Without any applicable function there is no index.
 * The interval adds per-function coefficient bounds (conservative, errors assumed aligned).
 */
final class BiteIndexCalculator
{
    /** @param array<string, mixed> $facts keys: country, method, month and factor names */
    public function assess(DiscoveryPackage $package, string $scientificName, array $facts): BiteIndexAssessment
    {
        $functions = array_values(array_filter($package->functions, static fn(DiscoveryFunction $f): bool => $f->scientificName === $scientificName));
        usort($functions, static fn(DiscoveryFunction $a, DiscoveryFunction $b): int => strcmp($a->id, $b->id));
        if ($functions === []) {
            return new BiteIndexAssessment(BiteIndexStatus::NoModel, null, null, null, null, [], $package->version, $package->packageSha256);
        }
        $log = 0.0;
        $low = 0.0;
        $high = 0.0;
        $contributions = [];
        $applicable = 0;
        foreach ($functions as $function) {
            $evaluation = $function->evaluate($facts);
            $ratio = null;
            if ($evaluation->status === DiscoveryStatus::Applicable) {
                /** @var int $month */
                $month = $facts['month'];
                /** @var int|float $value */
                $value = $facts[$function->factor];
                [$estimate, $lower, $upper] = $function->logRatioToTypical((float) $value, $month);
                $log += $estimate;
                $low += $lower;
                $high += $upper;
                $ratio = exp($estimate);
                $applicable++;
            }
            $contributions[] = new BiteIndexContribution($function->id, $evaluation->status, $ratio, $evaluation->missingFields, $evaluation->outOfDomainFields);
        }
        $completeness = $applicable / count($functions);
        if ($applicable === 0) {
            return new BiteIndexAssessment(BiteIndexStatus::InsufficientData, null, null, null, $completeness, $contributions, $package->version, $package->packageSha256);
        }

        return new BiteIndexAssessment(
            BiteIndexStatus::Computed,
            ActivityIndexScale::fromRateRatio(exp($log)),
            ActivityIndexScale::intervalFromRateRatios(new NumericInterval(exp($low), exp($high))),
            exp($log),
            $completeness,
            $contributions,
            $package->version,
            $package->packageSha256,
        );
    }
}
