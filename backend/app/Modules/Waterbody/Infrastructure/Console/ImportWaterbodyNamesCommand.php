<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Infrastructure\Console;

use App\Modules\Waterbody\Application\OsmNamesImporter;
use Illuminate\Console\Command;
use InvalidArgumentException;

final class ImportWaterbodyNamesCommand extends Command
{
    protected $signature = 'waterbody-names:import {path : OSM names NDJSON(.gz) prepared by tools/geodata/osm_names.py} {--sha256= : Expected SHA-256 of the file}';

    protected $description = 'Import or replace one region of OSM waterbody names (ODbL)';

    public function handle(OsmNamesImporter $importer): int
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
        $this->components->info("Dataset {$result['dataset']}: {$result['names']} names, {$result['waterbodies']} waterbodies named.");

        return self::SUCCESS;
    }
}
