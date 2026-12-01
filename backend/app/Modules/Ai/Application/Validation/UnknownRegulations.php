<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Validation;

use App\Shared\Contracts\Ai\AiRegulationDecision;
use App\Shared\Contracts\Ai\AiRegulationVerifier;
use App\Shared\Contracts\Operations\OperationContext;
use DateTimeImmutable;

/** Regulations module is not connected yet. Unknown is never permission. */
final readonly class UnknownRegulations implements AiRegulationVerifier
{
    public function decision(OperationContext $context, string $inputJson, DateTimeImmutable $at): AiRegulationDecision
    {
        return AiRegulationDecision::Unknown;
    }
}
