<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

use InvalidArgumentException;

/**
 * A confirmed relationship exported by the Statistical Discovery Engine (ADR-0011).
 *
 * The function is evaluated only inside its validated domain: factor range, countries,
 * fishing methods and months observed in the evidence. Outside that domain, or with an
 * unknown fact, no multiplier is produced; nothing is extrapolated or defaulted.
 */
final readonly class DiscoveryFunction
{
    /**
     * @param list<string> $countries
     * @param list<string> $methods
     * @param list<int> $months
     * @param array<int, float> $typicalByMonth typical factor value per calendar month (μ_typ)
     */
    public function __construct(
        public string $id,
        public string $scientificName,
        public string $factor,
        public DiscoveryShape $shape,
        public float $coefficient,
        public NumericInterval $coefficientInterval,
        public float $reference,
        public NumericInterval $factorRange,
        public array $countries,
        public array $methods,
        public array $months,
        public float $typical,
        public array $typicalByMonth,
    ) {
        foreach ([$typical, ...array_values($typicalByMonth)] as $value) {
            if (! is_finite($value) || $value < $factorRange->minimum || $value > $factorRange->maximum) {
                throw new InvalidArgumentException('Typical factor value outside the validated domain.');
            }
        }
        if ($coefficientInterval->minimum > $coefficient || $coefficientInterval->maximum < $coefficient) {
            throw new InvalidArgumentException('Coefficient outside its confidence interval.');
        }
        if ($coefficientInterval->minimum <= 0.0 && $coefficientInterval->maximum >= 0.0) {
            throw new InvalidArgumentException('Confirmed coefficient interval must exclude zero.');
        }
        if ($shape === DiscoveryShape::Log && $factorRange->minimum <= 0.0) {
            throw new InvalidArgumentException('Logarithmic function requires a positive domain.');
        }
        if ($shape === DiscoveryShape::Gaussian && ($coefficientInterval->maximum >= 0.0 || $reference < $factorRange->minimum || $reference > $factorRange->maximum)) {
            throw new InvalidArgumentException('Gaussian optimum requires negative curvature and an optimum inside the domain.');
        }
    }

    /** @param array<string, mixed> $facts keys: country, method, month and the factor name */
    public function evaluate(array $facts): DiscoveryEvaluation
    {
        $missing = [];
        $outside = [];
        foreach (['country', 'method', 'month', $this->factor] as $field) {
            if (! array_key_exists($field, $facts) || $facts[$field] === null) {
                $missing[] = $field;
            }
        }
        $value = $facts[$this->factor] ?? null;
        if ($value !== null && ((! is_int($value) && ! is_float($value)) || ! is_finite((float) $value))) {
            throw new InvalidArgumentException('Finite numeric factor value required.');
        }
        if (isset($facts['country']) && ! in_array($facts['country'], $this->countries, true)) {
            $outside[] = 'country';
        }
        if (isset($facts['method']) && ! in_array($facts['method'], $this->methods, true)) {
            $outside[] = 'method';
        }
        if (isset($facts['month']) && ! in_array($facts['month'], $this->months, true)) {
            $outside[] = 'month';
        }
        if ($value !== null && ((float) $value < $this->factorRange->minimum || (float) $value > $this->factorRange->maximum)) {
            $outside[] = $this->factor;
        }
        if ($missing !== []) {
            return new DiscoveryEvaluation($this->id, DiscoveryStatus::MissingFacts, null, null, $missing, $outside);
        }
        if ($outside !== []) {
            return new DiscoveryEvaluation($this->id, DiscoveryStatus::OutOfDomain, null, null, [], $outside);
        }
        $z = $this->transformed((float) $value);
        $bounds = [exp($this->coefficientInterval->minimum * $z), exp($this->coefficientInterval->maximum * $z)];
        sort($bounds);
        $multiplier = exp($this->coefficient * $z);
        if (! is_finite($multiplier) || ! is_finite($bounds[1])) {
            throw new InvalidArgumentException('Rate multiplier overflow.');
        }

        return new DiscoveryEvaluation($this->id, DiscoveryStatus::Applicable, $multiplier, new NumericInterval($bounds[0], $bounds[1]), [], []);
    }

    public function typicalFor(int $month): float
    {
        return $this->typicalByMonth[$month] ?? $this->typical;
    }

    /**
     * Log rate ratio to typical conditions of the month, with its coefficient bounds.
     * Only valid for an applicable evaluation (known facts inside the domain).
     *
     * @return array{float, float, float} estimate, lower, upper
     */
    public function logRatioToTypical(float $value, int $month): array
    {
        $delta = $this->transformed($value) - $this->transformed($this->typicalFor($month));
        $bounds = [$this->coefficientInterval->minimum * $delta, $this->coefficientInterval->maximum * $delta];
        sort($bounds);

        return [$this->coefficient * $delta, $bounds[0], $bounds[1]];
    }

    private function transformed(float $x): float
    {
        return match ($this->shape) {
            DiscoveryShape::Linear => $x - $this->reference,
            DiscoveryShape::Log => log($x) - $this->reference,
            DiscoveryShape::Gaussian => ($x - $this->reference) ** 2,
        };
    }
}
