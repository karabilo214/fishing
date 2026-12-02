<?php

declare(strict_types=1);

namespace App\Modules\Tackle\Http\Requests;

use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\ValidationException;

final class DeleteTackleRequest extends FormRequest
{
    /** @return array<string,list<string>> */
    public function rules(): array
    {
        return ['base_version' => ['required', 'integer', 'min:0'], 'delete_photos' => ['required', 'boolean'], 'delete_photo_ids' => ['sometimes', 'array', 'list'], 'delete_photo_ids.*' => ['required', 'uuid', 'distinct:ignore_case']];
    }
    protected function passedValidation(): void
    {
        if (array_diff(array_keys($this->all()), ['base_version', 'delete_photos', 'delete_photo_ids']) !== []) {
            throw ValidationException::withMessages(['request' => ['Unsupported deletion fields.']]);
        }
    }
}
