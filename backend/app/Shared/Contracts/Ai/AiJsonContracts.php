<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

use stdClass;

interface AiJsonContracts
{
    /** Trusted bundled schema specialised for one exact task. No caller-supplied schema URI. */
    public function schema(AiTaskType $task, AiContractDirection $direction, string $version): string;

    /** Structural validation only; does not authorise an external call or validate factual claims. */
    public function input(AiTaskConfiguration $configuration, string $json): stdClass;

    /** Not permission to display an answer or commit quota: semantic validation must follow. */
    public function output(AiTaskConfiguration $configuration, string $json): stdClass;
}
