<?php

declare(strict_types=1);

namespace App\Modules\Tackle\Domain;

final readonly class TackleRecord
{
    /** @param array<string,mixed> $data */
    public function __construct(public array $data) {}
}
