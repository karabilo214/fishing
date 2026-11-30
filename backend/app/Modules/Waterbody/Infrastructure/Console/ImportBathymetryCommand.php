<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Infrastructure\Console;

use App\Modules\Waterbody\Application\BathymetryImporter;
use Illuminate\Console\Command;
use InvalidArgumentException;

final class ImportBathymetryCommand extends Command
{
    protected $signature = 'bathymetry:import {path : Depth zones NDJSON(.gz) prepared by tools/geodata} {--sha256= : Expected SHA-256 of the file}';

    protected $description = 'Import or replace a measured depth dataset and link its zones to waterbodies';

    public function handle(BathymetryImporter $importer): int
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
            $result = $importer->import(NdjsonLines::read($path), $pin);
        } catch (InvalidArgumentException $error) {
            $this->components->error($error->getMessage());

            return self::FAILURE;
        }
        $this->components->info("Dataset {$result['dataset']}: {$result['zones']} zones, {$result['linked_zones']} linked to {$result['waterbodies']} waterbodies.");

        return self::SUCCESS;
    }
}
