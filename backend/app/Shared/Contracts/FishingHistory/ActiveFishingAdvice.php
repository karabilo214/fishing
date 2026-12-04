<?php

declare(strict_types=1);

namespace App\Shared\Contracts\FishingHistory;

use DateTimeImmutable;

interface ActiveFishingAdvice
{
    public const string INPUT = 'ai-no-bite-input/v1';
    public const string DISCLOSURE = 'ai-no-bite-disclosure/v1';

    /** @return array{revision:string,input:array<string,mixed>,data:array<string,mixed>} */
    public function source(string $owner, string $session, DateTimeImmutable $at): array;

    /** @param array<string,mixed> $data */
    public function matches(string $owner, string $session, string $revision, DateTimeImmutable $at, array $data): bool;
}
