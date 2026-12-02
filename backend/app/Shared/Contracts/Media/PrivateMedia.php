<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Media;

interface PrivateMedia
{
    /** Checks an immutable ready private photo reference without exposing file paths. */
    public function owns(string $ownerId, string $mediaId): bool;
}
