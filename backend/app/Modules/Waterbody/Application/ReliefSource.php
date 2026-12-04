<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

final readonly class ReliefSource
{
    /** @param array<string,mixed> $metadata */
    public function __construct(public array $metadata, public int $zoneCount, public string $fingerprint) {}
}
