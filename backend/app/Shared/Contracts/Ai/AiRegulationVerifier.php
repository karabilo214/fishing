<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

use App\Shared\Contracts\Operations\OperationContext;
use DateTimeImmutable;

/**
 * Implemented by the regulations module, not the model or an HTTP request body.
 * Prohibited means the requested action is prohibited for this task, place and time.
 */
interface AiRegulationVerifier
{
    public function decision(OperationContext $context, string $inputJson, DateTimeImmutable $at): AiRegulationDecision;
}
