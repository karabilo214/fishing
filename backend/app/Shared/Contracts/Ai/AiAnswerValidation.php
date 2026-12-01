<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

use App\Shared\Contracts\Operations\OperationContext;

interface AiAnswerValidation
{
    /**
     * Context and input are trusted server snapshots, never model-supplied authority.
     * @param list<string> $zoneIds IDs from the trusted zone-fact builder
     */
    public function validate(AiTaskConfiguration $configuration, OperationContext $context, string $inputJson, string $outputJson, array $zoneIds = []): CheckedAiAnswer;
}
