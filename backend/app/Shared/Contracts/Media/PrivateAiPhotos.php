<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Media;

interface PrivateAiPhotos
{
    /** Projects only a current owner-ready processed variant, never the local original. */
    public function project(string $ownerId, string $mediaId, ?string $expectedSourceSha256 = null): AiPhotoProjection;
}
