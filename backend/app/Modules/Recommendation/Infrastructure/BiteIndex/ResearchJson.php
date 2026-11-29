<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Infrastructure\BiteIndex;

use InvalidArgumentException;
use stdClass;

final readonly class ResearchJson
{
    /** @param array<string, mixed> $fields */
    private function __construct(private array $fields) {}

    public static function decode(string $json): self
    {
        if (strlen($json) > 1048576) {
            throw new InvalidArgumentException('Research JSON exceeds size limit.');
        }

        return self::object(json_decode($json, false, 64, JSON_THROW_ON_ERROR));
    }

    public static function object(mixed $value): self
    {
        if (! $value instanceof stdClass) {
            throw new InvalidArgumentException('Research object required.');
        }

        $fields = [];
        foreach (get_object_vars($value) as $key => $item) {
            if (! is_string($key)) {
                throw new InvalidArgumentException('Named research fields required.');
            }
            $fields[$key] = $item;
        }

        return new self($fields);
    }

    public function value(string $field): mixed
    {
        if (! array_key_exists($field, $this->fields)) {
            throw new InvalidArgumentException('Required research field missing.');
        }

        return $this->fields[$field];
    }

    public function string(string $field): string
    {
        $value = $this->value($field);
        if (! is_string($value) || $value === '') {
            throw new InvalidArgumentException('Research string required.');
        }

        return $value;
    }

    public function number(string $field): float
    {
        $value = $this->value($field);
        if ((! is_int($value) && ! is_float($value)) || ! is_finite((float) $value)) {
            throw new InvalidArgumentException('Finite research number required.');
        }

        return (float) $value;
    }

    /** @return list<mixed> */
    public function list(string $field): array
    {
        $value = $this->value($field);
        if (! is_array($value) || ! array_is_list($value) || $value === []) {
            throw new InvalidArgumentException('Non-empty research list required.');
        }

        return $value;
    }

    /** @return array<string, mixed> */
    public function fields(): array
    {
        return $this->fields;
    }

    public function expect(string $field, string|bool|null $expected): void
    {
        if ($this->value($field) !== $expected) {
            throw new InvalidArgumentException('Unsupported research format or state.');
        }
    }

    public function hash(string $field): string
    {
        $value = $this->string($field);
        if (preg_match('/^[a-f0-9]{64}$/D', $value) !== 1) {
            throw new InvalidArgumentException('SHA-256 required.');
        }

        return $value;
    }

    public function version(string $field): string
    {
        $value = $this->string($field);
        if (preg_match('/^\d+\.\d+\.\d+$/D', $value) !== 1) {
            throw new InvalidArgumentException('Semantic research version required.');
        }

        return $value;
    }

    public static function scalar(mixed $value): bool|int|float|string
    {
        if (! is_scalar($value) || (is_float($value) && ! is_finite($value))) {
            throw new InvalidArgumentException('Finite scalar required.');
        }

        return $value;
    }
}
