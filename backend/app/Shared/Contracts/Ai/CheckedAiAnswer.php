<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

/** Checks apply to structured facts/references. Free interpretation is not a catch guarantee. */
final readonly class CheckedAiAnswer
{
    /** @param list<string> $warnings Server-owned codes, to be localised by the delivery layer. */
    public function __construct(
        private string $answerJson,
        public AiRegulationDecision $regulations,
        public array $warnings,
        public string $checkedAt,
        public string $inputSha256,
    ) {}

    public function json(): string
    {
        return $this->answerJson;
    }
}
