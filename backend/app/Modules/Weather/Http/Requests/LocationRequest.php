<?php

declare(strict_types=1);

namespace App\Modules\Weather\Http\Requests;

use App\Modules\Weather\Domain\Coordinates;
use Illuminate\Foundation\Http\FormRequest;

final class LocationRequest extends FormRequest
{
    /** @return array<string, list<string>> */
    public function rules(): array
    {
        return [
            'lat' => ['required', 'numeric', 'between:-90,90'],
            'lon' => ['required', 'numeric', 'between:-180,180'],
            'date' => ['sometimes', 'date_format:Y-m-d'],
        ];
    }

    public function coordinates(): Coordinates
    {
        $lat = $this->validated('lat');
        $lon = $this->validated('lon');

        return new Coordinates(is_numeric($lat) ? (float) $lat : NAN, is_numeric($lon) ? (float) $lon : NAN);
    }
}
