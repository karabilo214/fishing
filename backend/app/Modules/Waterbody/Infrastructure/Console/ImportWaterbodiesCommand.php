<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Infrastructure\Console;

use App\Modules\Waterbody\Application\WaterbodyImporter;
use Generator;
use Illuminate\Console\Command;
use InvalidArgumentException;

final class ImportWaterbodiesCommand extends Command
{
    protected $signature = 'waterbodies:import {path : NDJSON(.gz) prepared by tools/geodata} {--sha256= : Expected SHA-256 of the file}';

    protected $description = 'Import or update waterbodies from a prepared, checksum-pinned GeoJSON lines file';

    public function handle(WaterbodyImporter $importer): int
    {
        $path = $this->argument('path');
        $pin = $this->option('sha256');
        if (str_contains($path, '://') || ! is_file($path) || ! is_readable($path)) {
            $this->components->error('Readable local file required.');

            return self::FAILURE;
        }
        if (! is_string($pin) || ! hash_equals($pin, (string) hash_file('sha256', $path))) {
            $this->components->error('File checksum does not match the --sha256 pin.');

            return self::FAILURE;
        }
        try {
            $result = $importer->import($this->lines($path));
        } catch (InvalidArgumentException $error) {
            $this->components->error($error->getMessage());

            return self::FAILURE;
        }
        $this->components->info("Imported {$result['imported']} waterbodies.");

        return self::SUCCESS;
    }

    /** @return Generator<int, string> */
    private function lines(string $path): Generator
    {
        $handle = str_ends_with($path, '.gz') ? gzopen($path, 'rb') : fopen($path, 'rb');
        if ($handle === false) {
            throw new InvalidArgumentException('File could not be opened.');
        }
        try {
            $number = 0;
            while (($line = str_ends_with($path, '.gz') ? gzgets($handle) : fgets($handle)) !== false) {
                yield $number++ => $line;
            }
        } finally {
            str_ends_with($path, '.gz') ? gzclose($handle) : fclose($handle);
        }
    }
}
