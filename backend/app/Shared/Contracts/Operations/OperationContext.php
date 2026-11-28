<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Operations;

/**
 * What a handler gets to work with. Payload holds only ids and scalars, never models.
 */
final readonly class OperationContext
{
    /**
     * @param  array<string, mixed>  $payload
     */
    public function __construct(
        public string $operationId,
        public string $userId,
        public array $payload,
    ) {}
}
