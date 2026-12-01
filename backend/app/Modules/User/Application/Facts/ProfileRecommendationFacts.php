<?php

declare(strict_types=1);

namespace App\Modules\User\Application\Facts;

use App\Modules\User\Domain\Enums\FishingMethod;
use App\Modules\User\Domain\Models\Profile;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Recommendation\DailyFactSource;
use App\Shared\Contracts\Recommendation\DailyFactsRequest;
use App\Shared\Contracts\Recommendation\FactSection;

final class ProfileRecommendationFacts implements DailyFactSource
{
    public function collect(DailyFactsRequest $request, GeoPoint $location): array
    {
        $profile = $request->userId === null ? null : Profile::query()->find($request->userId);

        return ['profile' => $profile === null ? FactSection::missing($request->userId === null ? 'guest' : 'profile_not_found') : FactSection::known([
            'country_code' => $profile->country_code, 'experience' => $profile->experience?->value,
            'fishing_from' => $profile->fishing_from?->value,
            'fishing_methods' => $profile->fishing_methods->map(static fn(FishingMethod $method): string => $method->value)->all(),
        ], [['id' => 'user_supplied_profile', 'updated_at' => $profile->updated_at->toIso8601String()]])];
    }
}
