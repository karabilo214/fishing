<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Http;

use stdClass;

final readonly class ProviderEnvelope
{
    public function __construct(public int $status, public ?stdClass $body, public ?string $requestId) {}
    public function transient(): bool
    {
        return $this->status >= 500 || in_array($this->status, [408, 429], true);
    }
}
