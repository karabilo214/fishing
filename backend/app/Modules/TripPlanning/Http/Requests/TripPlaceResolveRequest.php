<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Http\Requests;

use App\Shared\Contracts\Providers\GeoPoint;
use Illuminate\Foundation\Http\FormRequest;

final class TripPlaceResolveRequest extends FormRequest
{
    /** @return array<string,list<string>> */
    public function rules(): array
    {
        return ['latitude' => ['required', 'numeric', 'between:-90,90'], 'longitude' => ['required', 'numeric', 'between:-180,180'], 'language' => ['sometimes', 'nullable', 'string', 'regex:/^[a-z]{2}$/D']];
    }

    public function point(): GeoPoint
    {
        $lat = $this->validated('latitude');
        $lon = $this->validated('longitude');
        return new GeoPoint(is_numeric($lat) ? (float) $lat : NAN, is_numeric($lon) ? (float) $lon : NAN);
    }

    public function language(): ?string
    {
        $language = $this->validated('language');
        return is_string($language) ? $language : null;
    }
}
