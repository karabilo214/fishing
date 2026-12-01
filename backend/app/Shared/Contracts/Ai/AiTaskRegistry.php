<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

interface AiTaskRegistry
{
    /** Exact immutable revision only; never silently substitutes another model or instruction. */
    public function resolve(AiTaskType $task, string $version): AiTaskConfiguration;
}
