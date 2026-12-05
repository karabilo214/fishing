<?php

declare(strict_types=1);

namespace App\Shared\Contracts\FishingHistory;

use DateTimeImmutable;

interface ActiveFishingAdvice
{
    /** @var list<string> */
    public const array PHYSIOLOGY_COMPONENTS = [
        'temperature', 'oxygen', 'reproductive_phase', 'growth_metabolism', 'habitat_depth',
        'feeding_depth', 'food_base', 'daily_behavior', 'current', 'vegetation',
    ];

    public const string INPUT = 'ai-no-bite-input/v1';
    public const string DISCLOSURE = 'ai-no-bite-disclosure/v1';

    /** @return array{revision:string,input:array<string,mixed>,data:array<string,mixed>} */
    public function source(string $owner, string $session, DateTimeImmutable $at, ?string $targetSpecies = null): array;

    public function hasPlacePhoto(string $owner, string $session, string $media): bool;

    /** @param array<string,mixed> $data */
    public function matches(string $owner, string $session, string $revision, DateTimeImmutable $at, array $data, ?string $targetSpecies = null): bool;
}
