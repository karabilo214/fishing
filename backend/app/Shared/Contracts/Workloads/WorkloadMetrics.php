<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Workloads;

interface WorkloadMetrics
{
    public const string TAG = 'expensive-workload-metrics';

    /** @return array<string, array<string, bool|int>> Aggregate operational counters only. */
    public function workloadMetrics(): array;
}
