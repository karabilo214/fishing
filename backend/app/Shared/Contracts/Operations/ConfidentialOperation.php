<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Operations;

/** Opt-in encrypted result at rest and fresh read-time access validation. */
interface ConfidentialOperation extends OperationHandler
{
    /**
     * @param array<string,mixed> $result
     * @return array<string,mixed>
     */
    public function deliver(OperationContext $context, array $result): array;
}
