<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Infrastructure\Console;

use App\Modules\Waterbody\Application\ReliefBatch;
use Illuminate\Console\Command;
use InvalidArgumentException;

final class BuildReliefBatchCommand extends Command
{
    protected $signature = 'bathymetry:build-relief {dataset : Registered measured dataset ID} {--limit=25 : Maximum waterbodies in this page (1-100)} {--after= : Continue after this waterbody UUID} {--dry-run : List the page without building or writing snapshots}';
    protected $description = 'Explicitly prepare a bounded page of measured-relief snapshots, with a resume cursor';

    public function handle(ReliefBatch $batch): int
    {
        $limit = $this->option('limit');
        if (!is_string($limit) || !preg_match('/^[1-9][0-9]{0,2}$/D', $limit)) {
            $this->components->error('The limit must be an integer from 1 to 100.');
            return self::FAILURE;
        }
        try {
            $report = $batch->run($this->argument('dataset'), (int) $limit, $this->option('after'), (bool) $this->option('dry-run'));
        } catch (InvalidArgumentException $error) {
            $this->components->error($error->getMessage());
            return self::FAILURE;
        }
        $this->line(json_encode($report, JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES));
        return $report['failed'] === 0 ? self::SUCCESS : self::FAILURE;
    }
}
