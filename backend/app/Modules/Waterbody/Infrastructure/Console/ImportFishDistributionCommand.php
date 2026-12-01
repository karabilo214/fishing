<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Infrastructure\Console;

use App\Modules\Waterbody\Application\FishDistributionImporter;
use Illuminate\Console\Command;

final class ImportFishDistributionCommand extends Command
{
    protected $signature = 'fish-distribution:import {path} {--sha256= : SHA-256 of prepared NDJSON(.gz)}';

    protected $description = 'Import source-pinned basin species context without asserting lake presence';

    public function handle(FishDistributionImporter $importer): int
    {
        $path = $this->argument('path');
        $pin = $this->option('sha256');
        if (str_contains($path, '://') || ! is_file($path) || ! is_readable($path)
            || ! is_string($pin) || ! hash_equals($pin, (string) hash_file('sha256', $path))) {
            $this->components->error('Readable local file and matching --sha256 required.');

            return self::FAILURE;
        }
        $result = $importer->import(NdjsonLines::objects($path), $pin);
        $this->components->info(json_encode($result, JSON_THROW_ON_ERROR));

        return self::SUCCESS;
    }
}
