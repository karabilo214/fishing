<?php

declare(strict_types=1);

namespace App\Shared\DTO;

use InvalidArgumentException;
use stdClass;

/** Retains JSON object/list distinctions lost by PHP's associative decoding. */
final class JsonObjectShape
{
    /**
     * Values come only from the validated/normalised array. The raw document
     * supplies container shape, never additional keys or replacement values.
     *
     * @param array<string,mixed> $value
     * @return array<string,mixed>
     */
    public static function preserve(array $value, ?string $document): array
    {
        if ($document === null) {
            return $value;
        }
        $shape = json_decode($document, false, 512, JSON_THROW_ON_ERROR);
        if (! $shape instanceof stdClass) {
            throw new InvalidArgumentException('A JSON object document is required.');
        }
        /** @var array<string,mixed> $result */
        $result = (array) self::restore($value, $shape);
        return $result;
    }

    private static function restore(mixed $value, mixed $shape): mixed
    {
        $object = $value instanceof stdClass;
        if ($object) {
            $value = (array) $value;
        }
        if (! is_array($value)) {
            return $value;
        }
        $restored = [];
        foreach ($value as $key => $item) {
            $childShape = $shape instanceof stdClass ? ($shape->{(string) $key} ?? null) : (is_array($shape) ? ($shape[$key] ?? null) : null);
            $restored[$key] = self::restore($item, $childShape);
        }
        return $object || $shape instanceof stdClass ? (object) $restored : $restored;
    }
}
