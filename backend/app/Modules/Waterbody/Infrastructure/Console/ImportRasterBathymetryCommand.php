<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Infrastructure\Console;

use App\Modules\Waterbody\Application\RasterBathymetryImporter;
use Illuminate\Console\Command;
use InvalidArgumentException;

final class ImportRasterBathymetryCommand extends Command
{
    protected $signature = 'bathymetry:import-rasters {path : Original model rasters NDJSON(.gz) prepared by tools/geodata} {--sha256= : Expected SHA-256 of the file} {--append : Add only incoming lakes from the same source archive}';

    protected $description = 'Import original GLOBathy model rasters without creating measured depth zones';

    public function handle(RasterBathymetryImporter $importer): int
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
            $result = $importer->import(NdjsonLines::read($path), $pin, fn(int $count) => $this->line("Imported {$count} model rasters..."), $this->option('append') === true);
        } catch (InvalidArgumentException $error) {
            $this->components->error($error->getMessage());

            return self::FAILURE;
        }
        $this->components->info("Dataset {$result['dataset']}: {$result['tiles']} raster tiles for {$result['waterbodies']} waterbodies.");

        return self::SUCCESS;
    }
}
