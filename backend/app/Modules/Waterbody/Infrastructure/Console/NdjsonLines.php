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
}
