<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

interface AiTaskPlan
{
    /** @return non-empty-list<AiTaskConfiguration> Exact primary then optional fallback; no provider call. */
    public function configurations(AiTaskType $task): array;
}
