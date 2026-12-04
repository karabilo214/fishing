<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Infrastructure\Console;

use App\Modules\Waterbody\Application\ReliefSnapshots;
use Illuminate\Console\Command;
use Illuminate\Support\Str;
use InvalidArgumentException;

final class ReliefSnapshotCommand extends Command
{
    protected $signature = 'bathymetry:relief-snapshot {waterbody : Waterbody UUID} {dataset : Registered measured dataset ID} {--scope= : Complete survey scope key} {--build : Explicitly compute and save a missing or stale snapshot}';
    protected $description = 'Read stored relief and currentness, or explicitly build its server snapshot';

    public function handle(ReliefSnapshots $snapshots): int
    {
        $waterbody = $this->argument('waterbody');
        $dataset = $this->argument('dataset');
        if (!Str::isUuid($waterbody)) {
            $this->components->error('A waterbody UUID is required.');
            return self::FAILURE;
        }
        try {
            $report = $this->option('build') ? $snapshots->build($waterbody, $dataset, $this->option('scope')) : $snapshots->read($waterbody, $dataset, scope: $this->option('scope'));
        } catch (InvalidArgumentException $error) {
            $this->components->error($error->getMessage());
            return self::FAILURE;
        }
        $this->line(json_encode($report, JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_PRESERVE_ZERO_FRACTION));
        return self::SUCCESS;
    }
}
