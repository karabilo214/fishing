<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Instructions;

use App\Shared\Contracts\Ai\AiTaskType;

/** Immutable candidate text, not a model configuration or a release approval. */
final readonly class InstructionText
{
    public function __construct(public AiTaskType $task, public string $version, public string $body, public string $sha256) {}
}
