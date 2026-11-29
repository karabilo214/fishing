<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\BiteIndex;

use InvalidArgumentException;

final readonly class Condition
{
    /** @param non-empty-list<bool|int|float|string> $values */
    private function __construct(
        public string $field,
        public ConditionOperator $operator,
        public array $values,
    ) {
        if (preg_match('/^[a-z][a-z0-9_]*$/D', $field) !== 1) {
            throw new InvalidArgumentException('Invalid fact field.');
        }

        foreach ($values as $value) {
            if (is_float($value) && ! is_finite($value)) {
                throw new InvalidArgumentException('Condition values must be finite.');
            }
        }
    }

    public static function equals(string $field, bool|int|float|string $value): self
    {
        return new self($field, ConditionOperator::Equals, [$value]);
    }

    /** @param array<array-key, mixed> $values */
    public static function oneOf(string $field, array $values): self
    {
        if ($values === [] || ! array_is_list($values)) {
            throw new InvalidArgumentException('One-of values must be a non-empty list.');
        }

        $validated = array_map(static function (mixed $value): bool|int|float|string {
            if (! is_scalar($value)) {
                throw new InvalidArgumentException('Condition values must be scalar.');
            }

            return $value;
        }, $values);

        return new self($field, ConditionOperator::OneOf, $validated);
    }

    public static function between(string $field, int|float $minimum, int|float $maximum): self
    {
        if ($minimum > $maximum) {
            throw new InvalidArgumentException('Reversed fact bounds.');
        }

        return new self($field, ConditionOperator::Between, [$minimum, $maximum]);
    }

    public function accepts(bool|int|float|string $fact): bool
    {
        if (is_float($fact) && ! is_finite($fact)) {
            throw new InvalidArgumentException('Facts must be finite.');
        }

        if ($this->operator !== ConditionOperator::Between) {
            return in_array($fact, $this->values, true);
        }

        if (! is_int($fact) && ! is_float($fact)) {
            throw new InvalidArgumentException('Numeric fact required for a range.');
        }

        return $fact >= $this->values[0] && $fact <= $this->values[1];
    }
}
