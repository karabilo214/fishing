<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

use App\Shared\Contracts\Media\AiPhotoProjection;
use JsonSerializable;
use LogicException;
use SensitiveParameter;

final readonly class AiModelImage implements JsonSerializable
{
    public function __construct(public string $id, #[SensitiveParameter] public AiPhotoProjection $projection) {}
    public function jsonSerialize(): never
    {
        throw new LogicException('Private model images cannot be serialized.');
    }
    /** @return array<never,never> */
    public function __serialize(): array
    {
        throw new LogicException('Private model images cannot be serialized.');
    }
    /** @return array<string,mixed> */
    public function __debugInfo(): array
    {
        return ['id' => $this->id, 'bytes' => '[redacted]'];
    }
}
