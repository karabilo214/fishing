<?php

declare(strict_types=1);

namespace App\Modules\Catalogues\Domain;

use InvalidArgumentException;

/** ASCII keys, UTF-8 Unicode/slashes/line terminators unescaped; no floats; exactly one LF per entry. */
final class CatalogueJson
{
    public static function encode(mixed $value): string
    {
        return json_encode(self::ordered($value), JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_LINE_TERMINATORS);
    }
    private static function ordered(mixed $value): mixed
    {
        if (is_array($value)) {
            if (!array_is_list($value)) {
                foreach (array_keys($value) as $key) {
                    if (!is_string($key) || preg_match('/^[a-z][a-z0-9_]*$/D', $key) !== 1) {
                        throw new InvalidArgumentException('Invalid catalogue key.');
                    }
                }
                ksort($value, SORT_STRING);
            }
            return array_map(self::ordered(...), $value);
        }
        if ($value !== null && !is_string($value) && !is_int($value) && !is_bool($value)) {
            throw new InvalidArgumentException('Invalid catalogue value.');
        }
        return $value;
    }
}
