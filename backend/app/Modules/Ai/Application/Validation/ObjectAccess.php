<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Validation;

use App\Shared\Contracts\Ai\AiObjectKind;
use App\Shared\Contracts\Ai\AiObjectVerifier;
use App\Shared\Contracts\Ai\AiRejectionReason;
use App\Shared\Contracts\Ai\AiResponseRejected;
use Illuminate\Support\Str;
use LogicException;

final readonly class ObjectAccess
{
    /** @var array<string, AiObjectVerifier> */
    private array $verifiers;

    /** @param iterable<AiObjectVerifier> $verifiers */
    public function __construct(iterable $verifiers)
    {
        $registered = [];
        foreach ($verifiers as $verifier) {
            $kind = $verifier->kind()->value;
            if (isset($registered[$kind])) {
                throw new LogicException('Duplicate AI object verifier.');
            }
            $registered[$kind] = $verifier;
        }
        $this->verifiers = $registered;
    }

    public function check(string $ownerId, AiObjectKind $kind, string $id, ?string $waterbodyId = null, ?string $sha256 = null): void
    {
        $verifier = $this->verifiers[$kind->value] ?? null;
        if (! Str::isUuid($ownerId) || ! Str::isUuid($id) || $verifier === null
            || ! $verifier->allows(strtolower($ownerId), strtolower($id), $waterbodyId === null ? null : strtolower($waterbodyId), $sha256)) {
            throw new AiResponseRejected(AiRejectionReason::ObjectAccess);
        }
    }
}
