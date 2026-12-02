<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Evaluation;

use App\Shared\Contracts\Ai\AiObjectKind;
use App\Shared\Contracts\Ai\AiObjectVerifier;

/** Isolated synthetic evaluator only; NEVER registered as a production object verifier. */
final readonly class FixtureAccess implements AiObjectVerifier
{
    public const string ACTOR = '11111111-1111-4111-8111-111111111111';
    public const string WATERBODY = '22222222-2222-4222-8222-222222222222';
    public const string OBJECT = '33333333-3333-4333-8333-333333333333';

    public function __construct(private AiObjectKind $type, private bool $access) {}
    public function kind(): AiObjectKind
    {
        return $this->type;
    }
    public function allows(string $ownerId, string $id, ?string $waterbodyId, ?string $sha256): bool
    {
        return $this->access && $ownerId === self::ACTOR && $id === match ($this->type) {
            AiObjectKind::Account => self::ACTOR,
            AiObjectKind::Waterbody => self::WATERBODY,
            default => self::OBJECT,
        } && ($waterbodyId === null || $waterbodyId === self::WATERBODY)
            && ($this->type !== AiObjectKind::Photo || $sha256 === str_repeat('a', 64));
    }
}
