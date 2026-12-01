<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Infrastructure\Console;

use Generator;
use InvalidArgumentException;

/** Streams lines of a local, optionally gzip-compressed, newline-delimited JSON file. */
final class NdjsonLines
{
    /** @return Generator<int, string> */
    public static function read(string $path): Generator
    {
        $gzip = str_ends_with($path, '.gz');
        $handle = $gzip ? gzopen($path, 'rb') : fopen($path, 'rb');
        if ($handle === false) {
            throw new InvalidArgumentException('File could not be opened.');
        }
        try {
            $number = 0;
            while (($line = $gzip ? gzgets($handle) : fgets($handle)) !== false) {
                yield $number++ => $line;
            }
        } finally {
            $gzip ? gzclose($handle) : fclose($handle);
        }
    }

    /**
     * Decoded JSON objects of the non-empty lines.
     *
     * @return Generator<int, array<string, mixed>>
     */
    public static function objects(string $path): Generator
    {
        foreach (self::read($path) as $number => $line) {
            if (trim($line) === '') {
                continue;
            }
            $decoded = json_decode($line, true, 64, JSON_THROW_ON_ERROR);
            if (! is_array($decoded)) {
                throw new InvalidArgumentException('Line ' . ($number + 1) . ' is not a JSON object.');
            }
            /** @var array<string, mixed> $decoded */
            yield $number => $decoded;
        }
    }
}
