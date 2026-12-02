<?php

declare(strict_types=1);

namespace App\Modules\Tackle\Http\Requests;

use Illuminate\Foundation\Http\FormRequest;

final class ListTackleRequest extends FormRequest
{
    /** @return array<string,list<string>> */
    public function rules(): array
    {
        return ['after' => ['sometimes', 'uuid'], 'include_archived' => ['sometimes', 'boolean']];
    }

    protected function prepareForValidation(): void
    {
        if ($this->has('include_archived')) {
            $this->merge(['include_archived' => match ($this->input('include_archived')) {
                'true' => true,
                'false' => false,
                default => $this->input('include_archived'),
            }]);
        }
    }
}
