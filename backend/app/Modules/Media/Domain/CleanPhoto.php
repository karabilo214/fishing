<?php

declare(strict_types=1);

namespace App\Modules\Media\Domain;

use SensitiveParameter;

final readonly class CleanPhoto
{
    public function __construct(#[SensitiveParameter] public string $bytes, public string $mime, public int $width, public int $height) {}
}
