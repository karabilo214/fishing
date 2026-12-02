<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Http\Requests;

use App\Shared\Contracts\Providers\GeoPoint;
use Illuminate\Foundation\Http\FormRequest;

final class TripRouteRequest extends FormRequest
{
    /** @return array<string,list<string>> */
    public function rules(): array
    {
        return ['origin' => ['required', 'array:latitude,longitude'], 'destination' => ['required', 'array:latitude,longitude'],
            'origin.latitude' => ['required', 'numeric', 'between:-90,90'], 'origin.longitude' => ['required', 'numeric', 'between:-180,180'],
            'destination.latitude' => ['required', 'numeric', 'between:-90,90'], 'destination.longitude' => ['required', 'numeric', 'between:-180,180']];
    }

    public function point(string $field): GeoPoint
    {
        $lat = $this->validated($field . '.latitude');
        $lon = $this->validated($field . '.longitude');
        return new GeoPoint(is_numeric($lat) ? (float) $lat : NAN, is_numeric($lon) ? (float) $lon : NAN);
    }
}
