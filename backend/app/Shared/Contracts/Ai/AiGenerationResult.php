<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

/** Only a checked answer reaches the caller; adapter replies remain internal. */
final readonly class AiGenerationResult
{
    public function __construct(
        public CheckedAiAnswer $answer,
        public string $taskVersion,
        public string $modelKey,
        public bool $usedFallback,
        public int $calls,
        public bool $replayed = false,
    ) {}
}
