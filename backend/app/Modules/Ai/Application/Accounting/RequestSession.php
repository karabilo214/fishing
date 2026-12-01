<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Accounting;

/** Internal accounting identity, never model-supplied. */
final readonly class RequestSession
{
    public function __construct(public string $id, public string $operationId) {}
}
