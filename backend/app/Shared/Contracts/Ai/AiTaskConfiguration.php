<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

/** Reproducible server-side configuration, not a validated AI response or permission to call a provider. */
final readonly class AiTaskConfiguration
{
    public function __construct(
        public AiTaskType $task,
        public string $version,
        public string $modelKey,
        public string $provider,
        public string $remoteModel,
        public bool $acceptsImages,
        public int $modelMaxOutputTokens,
        public string $instructionVersion,
        public string $instruction,
        public string $instructionSha256,
        public string $inputContractVersion,
        public string $outputContractVersion,
        public int $maxOutputTokens,
    ) {}
}
