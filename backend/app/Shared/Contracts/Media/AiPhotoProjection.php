<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Media;

use JsonSerializable;
use LogicException;
use SensitiveParameter;

/** Private in-memory bytes only. Never serialize this object into HTTP responses or logs. */
final readonly class AiPhotoProjection implements JsonSerializable
{
    public const string REVISION = 'media-ai-photo/jpeg90-webp90-resampled-gd/v1';
    public string $revision;

    public function __construct(public string $sourceSha256, public string $sha256, #[SensitiveParameter] public string $bytes, public string $mime, public int $width, public int $height)
    {
        $this->revision = self::REVISION;
    }
    public function jsonSerialize(): never
    {
        throw new LogicException('Private photo projections cannot be serialized.');
    }

    /** @return array<never,never> */
    public function __serialize(): array
    {
        throw new LogicException('Private photo projections cannot be serialized.');
    }
    /** @return array<string,mixed> */
    public function __debugInfo(): array
    {
        return ['mime' => $this->mime, 'width' => $this->width, 'height' => $this->height, 'revision' => $this->revision, 'bytes' => '[redacted]'];
    }

}
