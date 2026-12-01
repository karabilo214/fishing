<?php

declare(strict_types=1);

namespace App\Modules\Ai\Domain;

use InvalidArgumentException;

/** Strict manifest fields: reject typos and accidental credentials instead of ignoring them. */
final readonly class RegistryRecord
{
    /** @param array<array-key, mixed> $data */
    public function __construct(private array $data) {}

    /** @param list<string> $keys */
    public function keys(array $keys): void
    {
        $actual = array_keys($this->data);
        sort($actual);
        sort($keys);
        if ($actual !== $keys) {
            throw new InvalidArgumentException('Unexpected or missing AI registry fields.');
        }
    }

    public function text(string $key, int $maxBytes): string
    {
        $value = $this->data[$key] ?? null;
        if (! is_string($value) || trim($value) === '' || strlen($value) > $maxBytes
            || ! mb_check_encoding($value, 'UTF-8') || str_contains($value, "\0")) {
            throw new InvalidArgumentException('Invalid AI registry text.');
        }
        return $value;
    }

    public function key(string $key): string
    {
        $value = $this->text($key, 128);
        if (! preg_match('/^[a-zA-Z0-9][a-zA-Z0-9._:\/-]*$/D', $value)) {
            throw new InvalidArgumentException('Invalid AI registry identifier.');
        }
        return $value;
    }

    public function positiveInt(string $key): int
    {
        $value = $this->data[$key] ?? null;
        if (! is_int($value) || $value < 1 || $value > 2_147_483_647) {
            throw new InvalidArgumentException('Invalid AI token limit.');
        }
        return $value;
    }

    public function boolean(string $key): bool
    {
        $value = $this->data[$key] ?? null;
        return is_bool($value) ? $value : throw new InvalidArgumentException('Invalid AI model capability.');
    }
}
