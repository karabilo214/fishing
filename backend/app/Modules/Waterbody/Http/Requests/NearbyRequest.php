<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Requests;

use Illuminate\Foundation\Http\FormRequest;

final class NearbyRequest extends FormRequest
{
    /** @return array<string, list<string>> */
    public function rules(): array
    {
        return [
            'lat' => ['required', 'numeric', 'between:-90,90'],
            'lon' => ['required', 'numeric', 'between:-180,180'],
            'radius_m' => ['sometimes', 'integer', 'min:100', 'max:50000'],
            'limit' => ['sometimes', 'integer', 'min:1', 'max:100'],
        ];
    }

    public function number(string $key, float $default): float
    {
        $value = $this->validated($key);

        return is_numeric($value) ? (float) $value : $default;
    }
}
