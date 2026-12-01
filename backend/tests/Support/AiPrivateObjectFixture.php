<?php

declare(strict_types=1);

namespace Tests\Support;

use App\Shared\Contracts\Ai\AiObjectKind;
use App\Shared\Contracts\Ai\AiObjectVerifier;
use Illuminate\Support\Facades\DB;

/** Test-only ownership storage. Production modules must provide their own policies. */
final readonly class AiPrivateObjectFixture implements AiObjectVerifier
{
    public function __construct(private AiObjectKind $objectKind) {}

    public function kind(): AiObjectKind
    {
        return $this->objectKind;
    }

    public function allows(string $ownerId, string $id, ?string $waterbodyId, ?string $sha256): bool
    {
        $query = DB::table('ai_test_objects')->where('owner_id', $ownerId)->where('id', $id)
            ->where('kind', $this->objectKind->value)->whereNull('deleted_at');
        if ($waterbodyId !== null) {
            $query->where('waterbody_id', $waterbodyId);
        }
        if ($this->objectKind === AiObjectKind::Photo) {
            $query->where('sha256', $sha256);
        }
        return $query->exists();
    }
}
