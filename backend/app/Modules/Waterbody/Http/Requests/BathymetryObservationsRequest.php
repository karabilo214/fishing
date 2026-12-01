<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Requests;

use Illuminate\Foundation\Http\FormRequest;

final class BathymetryObservationsRequest extends FormRequest
{
    public function authorize(): bool
    {
        return true;
    }

    /** @return array<string, list<string>> */
    public function rules(): array
    {
        return ['limit' => ['sometimes', 'integer', 'between:1,500'], 'after' => ['sometimes', 'string', 'regex:/^depth_(points|contours):[0-9]+$/D']];
    }
}
