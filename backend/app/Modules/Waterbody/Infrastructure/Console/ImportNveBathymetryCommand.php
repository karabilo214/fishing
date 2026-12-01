<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Infrastructure\Console;

use App\Modules\Waterbody\Application\NveBathymetryImporter;
use Illuminate\Console\Command;
use InvalidArgumentException;

final class ImportNveBathymetryCommand extends Command
{
    protected $signature = 'bathymetry:import-nve {path : NVE observations NDJSON(.gz) prepared by tools/geodata} {--sha256= : Expected SHA-256 of the file}';

    protected $description = 'Import NVE surveys and soundings while preserving quarantine and source metadata';

    public function handle(NveBathymetryImporter $importer): int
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
        $this->components->info("Dataset {$result['dataset']}: {$result['observations']} observations, {$result['linked_observations']} linked to {$result['waterbodies']} waterbodies; {$result['quarantined']} quarantined.");

        return self::SUCCESS;
    }
}
