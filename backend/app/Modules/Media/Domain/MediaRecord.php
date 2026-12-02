<?php

declare(strict_types=1);

namespace App\Modules\Media\Domain;

final readonly class MediaRecord
{
    /** @param array<string,mixed> $data */
    public function __construct(public array $data) {}
}
