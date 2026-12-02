<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Evaluation;

use App\Shared\Contracts\Ai\AiRegulationDecision;
use App\Shared\Contracts\Ai\AiRegulationVerifier;
use App\Shared\Contracts\Operations\OperationContext;
use DateTimeImmutable;

/** Synthetic decision fixture, not a legal source or a production binding. */
final readonly class FixtureRegulations implements AiRegulationVerifier
{
    public function __construct(private AiRegulationDecision $value) {}
    public function decision(OperationContext $context, string $inputJson, DateTimeImmutable $at): AiRegulationDecision
    {
        return $this->value;
    }
}
