<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Requests;

use App\Shared\Contracts\Providers\TravelMode;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

final class RouteRequest extends FormRequest
{
    /** @return array<string, list<mixed>> */
    public function rules(): array
    {
        return [
            /** Approximate start; rounded to 0.01° on the server as well. */
            'lat' => ['required', 'numeric', 'between:-90,90'],
            'lon' => ['required', 'numeric', 'between:-180,180'],
            'mode' => ['sometimes', Rule::enum(TravelMode::class)],
            'destination_lat' => ['required_with:destination_lon', 'numeric', 'between:-90,90'],
            'destination_lon' => ['required_with:destination_lat', 'numeric', 'between:-180,180'],
        ];
    }

    public function number(string $key): float
    {
        $value = $this->validated($key);

        return is_numeric($value) ? (float) $value : 0.0;
    }

    public function optionalNumber(string $key): ?float
    {
        $value = $this->validated($key);

        return is_numeric($value) ? (float) $value : null;
    }

    public function mode(): TravelMode
    {
        $value = $this->validated('mode');

        return TravelMode::tryFrom(is_string($value) ? $value : '') ?? TravelMode::Driving;
    }
}
