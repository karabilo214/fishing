<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

use RuntimeException;

/** Contains no payload, schema validation tree, personal values or exception chain. */
final class AiContractViolation extends RuntimeException
{
    public function __construct(public readonly AiContractDirection $direction)
    {
        parent::__construct('AI JSON contract validation failed.');
    }
}
