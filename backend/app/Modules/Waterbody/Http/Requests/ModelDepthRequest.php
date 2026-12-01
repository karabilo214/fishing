<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Requests;

use Illuminate\Foundation\Http\FormRequest;

final class ModelDepthRequest extends FormRequest
{
    public function authorize(): bool
    {
        return true;
    }

    /** @return array<string, list<string>> */
    public function rules(): array
    {
        return ['lat' => ['required', 'numeric', 'between:-90,90'], 'lon' => ['required', 'numeric', 'between:-180,180']];
    }
}
