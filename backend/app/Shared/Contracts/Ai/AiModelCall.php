<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

use SensitiveParameter;

/** Minimized ai-disclosure/v2 transport call; never log its instruction, input or schema data. */
final readonly class AiModelCall
{
    /** @param list<AiModelImage> $images */
    public function __construct(
        public AiTaskConfiguration $configuration,
        public string $inputJson,
        public string $outputSchema,
        public float $timeoutSeconds,
        public string $idempotencyKey,
        #[SensitiveParameter]
        public array $images = [],
    ) {}
}
