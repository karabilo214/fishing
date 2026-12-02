<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

/** Minimized ai-disclosure/v1 transport call; never log its instruction, input or schema data. */
final readonly class AiModelCall
{
    public function __construct(
        public AiTaskConfiguration $configuration,
        public string $inputJson,
        public string $outputSchema,
        public float $timeoutSeconds,
        public string $idempotencyKey,
    ) {}
}
