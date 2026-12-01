<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

use App\Shared\Contracts\Operations\OperationContext;

interface AiGeneration
{
    /** @param list<string> $zoneIds Trusted server-scoped zone references */
    public function generate(AiTaskType $task, OperationContext $context, string $inputJson, array $zoneIds = []): AiGenerationResult;
}
