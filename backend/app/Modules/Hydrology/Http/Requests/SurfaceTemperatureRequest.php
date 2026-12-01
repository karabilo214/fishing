<?php

declare(strict_types=1);

namespace App\Modules\Hydrology\Http\Requests;

use App\Shared\Contracts\Providers\GeoPoint;
use Illuminate\Foundation\Http\FormRequest;

final class SurfaceTemperatureRequest extends FormRequest
{
    /** @return array<string, list<string>> */
    public function rules(): array
    {
        return [
            'lat' => ['required', 'numeric', 'between:-90,90'],
            'lon' => ['required', 'numeric', 'between:-180,180'],
            'kind' => ['required', 'string', 'in:lake,reservoir,regulated_lake,pond,river,sea'],
        ];
    }

    public function point(): GeoPoint
    {
        $lat = $this->validated('lat');
        $lon = $this->validated('lon');

        return new GeoPoint(is_numeric($lat) ? (float) $lat : NAN, is_numeric($lon) ? (float) $lon : NAN);
    }

    public function kind(): string
    {
        $kind = $this->validated('kind');

        return is_string($kind) ? $kind : '';
    }
}
