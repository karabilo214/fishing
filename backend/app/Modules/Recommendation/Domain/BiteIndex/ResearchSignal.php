<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

use InvalidArgumentException;

final readonly class ResearchSignal
{
    private function __construct(
        public SignalMode $mode,
        public ?Condition $rangeCondition,
        private ?float $reference,
        private NumericInterval $coefficients,
    ) {}

    public static function linear(string $field, NumericInterval $bounds, float $reference, NumericInterval $coefficients): self
    {
        return self::numeric(SignalMode::Linear, $field, $bounds, $reference, $coefficients);
    }

    public static function logRatio(string $field, NumericInterval $bounds, float $reference, NumericInterval $coefficients): self
    {
        if ($bounds->minimum <= 0) {
            throw new InvalidArgumentException('Log-ratio inputs must be positive.');
        }

        return self::numeric(SignalMode::LogRatio, $field, $bounds, $reference, $coefficients);
    }

    public static function directionOnly(bool $increase): self
    {
        return new self(SignalMode::DirectionOnly, null, null, new NumericInterval($increase ? 0 : -1, $increase ? 1 : 0));
    }

    private static function numeric(SignalMode $mode, string $field, NumericInterval $bounds, float $reference, NumericInterval $coefficients): self
    {
        if (! is_finite($reference) || $reference < $bounds->minimum || $reference > $bounds->maximum) {
            throw new InvalidArgumentException('Reference must be finite and inside observed bounds.');
        }

        return new self($mode, Condition::between($field, $bounds->minimum, $bounds->maximum), $reference, $coefficients);
    }

    public function adjustment(float $gain, ?float $fact): NumericInterval
    {
        if (! is_finite($gain) || $gain <= 0 || $gain > 100) {
            throw new InvalidArgumentException('Explicit scenario gain must be in (0, 100].');
        }

        if ($this->mode === SignalMode::DirectionOnly) {
            return new NumericInterval($gain * $this->coefficients->minimum, $gain * $this->coefficients->maximum);
        }

        if ($fact === null || $this->rangeCondition === null || $this->reference === null || ! $this->rangeCondition->accepts($fact)) {
            throw new InvalidArgumentException('Numeric fact inside observed bounds required.');
        }

        $predictor = $this->mode === SignalMode::LogRatio ? log($fact) - log($this->reference) : $fact - $this->reference;
        $first = $this->coefficients->minimum * $predictor;
        $second = $this->coefficients->maximum * $predictor;

        if (! is_finite($predictor) || ! is_finite($first) || ! is_finite($second)) {
            throw new InvalidArgumentException('Signal arithmetic overflow.');
        }

        return new NumericInterval($gain * max(-1, min(1, min($first, $second))), $gain * max(-1, min(1, max($first, $second))));
    }
}
