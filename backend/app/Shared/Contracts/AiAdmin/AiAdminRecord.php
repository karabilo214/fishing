<?php

declare(strict_types=1);

namespace App\Shared\Contracts\AiAdmin;

/** Public administration data only; never private generation inputs, outputs or transport keys. */
final readonly class AiAdminRecord
{
    /** @param array<string,mixed> $data */
    public function __construct(public array $data) {}
}
