<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application\Ai;

use App\Shared\Contracts\Ai\AiObjectKind;
use App\Shared\Contracts\Ai\AiObjectVerifier;
use Illuminate\Database\ConnectionInterface;

/** Catalogue waterbodies are public, unlike user-selected points and private fishing zones. */
final readonly class WaterbodyObjectVerifier implements AiObjectVerifier
{
    public function __construct(private ConnectionInterface $db) {}

    public function kind(): AiObjectKind
    {
        return AiObjectKind::Waterbody;
    }

    public function allows(string $ownerId, string $id, ?string $waterbodyId, ?string $sha256): bool
    {
        return ($waterbodyId === null || $waterbodyId === $id) && $this->db->table('waterbodies')->where('id', $id)->exists();
    }
}
