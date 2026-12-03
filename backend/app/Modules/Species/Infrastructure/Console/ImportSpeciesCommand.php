<?php

declare(strict_types=1);

namespace App\Modules\Species\Infrastructure\Console;

use App\Modules\Species\Application\CatalogueImporter;
use Illuminate\Console\Command;
use InvalidArgumentException;
use Throwable;

final class ImportSpeciesCommand extends Command
{
    protected $signature = 'species:import {path} {--sha256= : Exact source SQLite SHA-256} {--report= : Local merge-report JSON} {--report-sha256= : Exact report SHA-256} {--dry-run : Validate only; never writes PostgreSQL} {--publish : Atomically publish a completely validated taxonomy slice}';
    protected $description = 'Validate a readonly source snapshot; publish taxonomy/name aliases only with explicit --publish';
    public function handle(CatalogueImporter $importer): int
    {
        try {
            $source = $this->argument('path');
            $pin = $this->option('sha256');
            $report = $this->option('report');
            $reportPin = $this->option('report-sha256');
            if (!is_string($pin) || !is_string($report) || !is_string($reportPin)) {
                throw new InvalidArgumentException();
            }
            if ($this->option('dry-run') && $this->option('publish')) {
                throw new InvalidArgumentException();
            }
            $stage = $importer->prepare($source, $pin, $report, $reportPin);
            $result = $this->option('publish') ? $importer->publish($stage) : ['version' => $stage->version,'count' => $stage->count,'published' => false,'canonical_bytes' => $stage->canonicalBytes,'canonical_gzip_bytes' => $stage->canonicalGzipBytes];
            $this->components->info(json_encode($result, JSON_THROW_ON_ERROR));
            return self::SUCCESS;
        } catch (Throwable) {
            $this->components->error('Species snapshot validation or publication failed; no incomplete release was activated.');
            return self::FAILURE;
        }
    }
}
