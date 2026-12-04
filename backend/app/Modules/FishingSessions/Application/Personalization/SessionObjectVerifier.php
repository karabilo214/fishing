<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Application\Personalization;

use App\Shared\Contracts\Ai\AiObjectKind;
use App\Shared\Contracts\Ai\AiObjectVerifier;
use Illuminate\Database\ConnectionInterface;

final readonly class SessionObjectVerifier implements AiObjectVerifier
{
    public function __construct(private ConnectionInterface $db) {}

    public function kind(): AiObjectKind
    {
        return AiObjectKind::Session;
    }

    public function allows(string $ownerId, string $id, ?string $waterbodyId, ?string $sha256): bool
    {
        // Cross-waterbody personal history is allowed; ownership and completion are mandatory.
        return $this->db->table('fishing_sessions')->where('user_id', $ownerId)->where('id', $id)
            ->where('deleted', false)->whereNotNull('ended_at')->exists();
    }
}
