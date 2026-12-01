<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Recommendation;

interface RecommendationWaterbodies
{
    public function find(string $id): ?RecommendationWaterbody;
}
