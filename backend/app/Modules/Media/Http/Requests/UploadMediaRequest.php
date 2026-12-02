<?php

declare(strict_types=1);

namespace App\Modules\Media\Http\Requests;

use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\ValidationException;

final class UploadMediaRequest extends FormRequest
{
    /** @return array<string,list<string>> */
    public function rules(): array
    {
        return [
            'id' => ['required', 'uuid'],
            'purpose' => ['required', 'string', 'in:fish,waterbody,tackle,gallery'],
            'processed' => ['required', 'file', 'max:8192'],
            'thumbnail' => ['required', 'file', 'max:512'],
            'processed_sha256' => ['required', 'string', 'regex:/^[a-f0-9]{64}$/D'],
            'thumbnail_sha256' => ['required', 'string', 'regex:/^[a-f0-9]{64}$/D'],
        ];
    }

    protected function passedValidation(): void
    {
        if (array_diff(array_keys($this->all()), array_keys($this->rules())) !== []) {
            throw ValidationException::withMessages(['request' => ['Unsupported media fields.']]);
        }
    }
}
