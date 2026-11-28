<?php

declare(strict_types=1);

namespace App\Modules\User\Http\Resources;

use App\Modules\User\Application\ProfileData;
use App\Modules\User\Domain\Enums\FishingMethod;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * @property ProfileData $resource
 */
final class ProfileResource extends JsonResource
{
    public function __construct(ProfileData $data)
    {
        parent::__construct($data);
    }

    /**
     * @return array<string, mixed>
     */
    public function toArray(Request $request): array
    {
        $profile = $this->resource->profile;
        $preferences = $this->resource->preferences;

        return [
            'public_id' => $profile->public_id,
            'nickname' => $profile->nickname,
            'country_code' => $profile->country_code,
            'experience' => $profile->experience?->value,
            'fishing_from' => $profile->fishing_from?->value,
            'fishing_methods' => $profile->fishing_methods->map(fn(FishingMethod $method): string => $method->value)->values()->all(),
            'locale' => $this->resource->locale,
            'units' => [
                'length' => $preferences->length_unit->value,
                'distance' => $preferences->distance_unit->value,
                'weight' => $preferences->weight_unit->value,
                'temperature' => $preferences->temperature_unit->value,
                'speed' => $preferences->speed_unit->value,
                'pressure' => $preferences->pressure_unit->value,
            ],
        ];
    }
}
