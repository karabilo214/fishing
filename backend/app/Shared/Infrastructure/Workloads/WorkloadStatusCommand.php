<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Workloads;

use App\Shared\Contracts\Workloads\WorkloadMetrics;
use Illuminate\Console\Command;
use Illuminate\Contracts\Config\Repository as Config;
use Illuminate\Contracts\Container\Container;
use Psr\Log\LoggerInterface;

final class WorkloadStatusCommand extends Command
{
    protected $signature = 'workloads:status {--warn : Log an aggregate warning when workloads are unhealthy}';
    protected $description = 'Shows workload capacity, delays and provider outages without request data';

    public function handle(Container $container, Config $config, LoggerInterface $logger): int
    {
        $metrics = [];
        /** @var iterable<WorkloadMetrics> $sources */
        $sources = $container->tagged(WorkloadMetrics::TAG);
        foreach ($sources as $source) {
            $metrics += $source->workloadMetrics();
        }
        $threshold = max(1, $config->integer('workloads.oldest_pending_warning_seconds'));
        foreach ($metrics as $name => $counters) {
            $pending = ($counters['pending'] ?? 0) + ($counters['awaiting_import'] ?? 0);
            $outstanding = $pending + ($counters['running'] ?? 0);
            if ($this->option('warn') && (
                ($counters['oldest_pending_seconds'] ?? 0) >= $threshold
                || ($counters['circuit_open'] ?? false)
                || ($pending > 0 && $outstanding >= ($counters['limit'] ?? PHP_INT_MAX))
                || ($pending > 0 && ($counters['started_today'] ?? 0) >= ($counters['daily_limit'] ?? PHP_INT_MAX))
            )) {
                $logger->warning('Expensive workload delayed or saturated', ['workload' => $name, ...$counters]);
            }
        }
        $this->line(json_encode($metrics, JSON_THROW_ON_ERROR));

        return self::SUCCESS;
    }
}
