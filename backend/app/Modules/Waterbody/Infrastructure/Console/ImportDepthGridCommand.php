<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Infrastructure\Console;

use App\Modules\Waterbody\Application\DepthGridImporter;
use Illuminate\Console\Command;
use InvalidArgumentException;

final class ImportDepthGridCommand extends Command
{
    protected $signature = 'bathymetry:import-depth-grid {path : fused-nearshore-v1 NDJSON(.gz) prepared by tools/geodata} {--sha256= : Expected SHA-256 of the file}';

    protected $description = 'Import fused nearshore depth grids (satellites, measured maps and models, ADR-0062)';

    public function handle(DepthGridImporter $importer): int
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
            $result = $importer->import(NdjsonLines::read($path), $pin, fn(int $count) => $this->line("Imported {$count} grid tiles..."));
        } catch (InvalidArgumentException $error) {
            $this->components->error($error->getMessage());

            return self::FAILURE;
        }
        $this->components->info("Build {$result['build']}: {$result['tiles']} grid tiles for {$result['waterbodies']} waterbodies.");

        return self::SUCCESS;
    }
}
