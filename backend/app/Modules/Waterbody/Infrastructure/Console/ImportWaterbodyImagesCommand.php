<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Infrastructure\Console;

use App\Modules\Waterbody\Application\WaterbodyImagesImporter;
use Illuminate\Console\Command;
use InvalidArgumentException;

final class ImportWaterbodyImagesCommand extends Command
{
    protected $signature = 'waterbody-images:import {manifest : NDJSON manifest from tools/geodata; the .webp files lie next to it}';

    protected $description = 'Import waterbody pictures (Sentinel-2 views, Wikimedia Commons photos) with their licence facts';

    public function handle(WaterbodyImagesImporter $importer): int
    {
        $manifest = $this->argument('manifest');
        if (str_contains($manifest, '://') || ! is_file($manifest) || ! is_readable($manifest)) {
            $this->components->error('Readable local manifest required.');

            return self::FAILURE;
        }
        try {
            $result = $importer->import(NdjsonLines::objects($manifest), dirname($manifest));
        } catch (InvalidArgumentException $error) {
            $this->components->error($error->getMessage());

            return self::FAILURE;
        }
        $this->components->info("{$result['imported']} pictures imported, {$result['skipped']} for unknown waterbodies skipped.");

        return self::SUCCESS;
    }
}
