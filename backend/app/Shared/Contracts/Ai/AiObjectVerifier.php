<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

/** Owning modules check current existence, access and scope. An absent verifier means denial. */
interface AiObjectVerifier
{
    public const string TAG = 'ai.object_verifiers';

    public function kind(): AiObjectKind;

    /** Photo verifiers must also compare the expected content digest; zones must match the waterbody. */
    public function allows(string $ownerId, string $id, ?string $waterbodyId, ?string $sha256): bool;
}
