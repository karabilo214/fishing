<?php

declare(strict_types=1);

namespace App\Modules\Tackle\Application\Ai;

use App\Shared\Contracts\Ai\AiObjectKind;
use App\Shared\Contracts\Ai\AiObjectVerifier;
use App\Shared\Contracts\Tackle\OwnedTackle;

final readonly class TackleObjectVerifier implements AiObjectVerifier
{
    public function __construct(private OwnedTackle $tackle) {}
    public function kind(): AiObjectKind
    {
        return AiObjectKind::Tackle;
    }
    public function allows(string $ownerId, string $id, ?string $waterbodyId, ?string $sha256): bool
    {
        return $this->tackle->eligible($ownerId, $id);
    }
}
