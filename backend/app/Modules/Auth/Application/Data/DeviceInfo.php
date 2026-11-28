<?php

declare(strict_types=1);

namespace App\Modules\Auth\Application\Data;

final readonly class DeviceInfo
{
    public function __construct(
        public string $name,
        public string $platform,
        public ?string $appVersion = null,
    ) {}
}
