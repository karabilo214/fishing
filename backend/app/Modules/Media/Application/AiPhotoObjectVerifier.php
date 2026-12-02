<?php

declare(strict_types=1);

namespace App\Modules\Media\Application;

use App\Shared\Contracts\Ai\AiObjectKind;
use App\Shared\Contracts\Ai\AiObjectVerifier;
use App\Shared\Contracts\Media\PrivateAiPhotos;
use Throwable;

final readonly class AiPhotoObjectVerifier implements AiObjectVerifier
{
    public function __construct(private PrivateAiPhotos $photos) {}
    public function kind(): AiObjectKind
    {
        return AiObjectKind::Photo;
    }
    public function allows(string $ownerId, string $id, ?string $waterbodyId, ?string $sha256): bool
    {
        if ($sha256 === null) {
            return false;
        }
        try {
            $this->photos->project($ownerId, $id, $sha256);
            return true;
        } catch (Throwable) {
            return false;
        }
    }
}
