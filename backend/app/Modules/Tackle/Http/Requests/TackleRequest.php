<?php

declare(strict_types=1);

namespace App\Modules\Tackle\Http\Requests;

use App\Modules\Tackle\Application\TackleRules;
use Closure;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\ValidationException;

final class TackleRequest extends FormRequest
{
    /** @return array<string,list<string|Closure>> */
    public function rules(): array
    {
        return [...TackleRules::rules($this->isMethod('PATCH')), ...($this->isMethod('POST') ? ['id' => ['required', 'uuid']] : ['base_version' => ['required', 'integer', 'min:1']])];
    }

    protected function passedValidation(): void
    {
        $allowed = array_filter(array_keys($this->rules()), static fn(string $key): bool => ! str_contains($key, '.'));
        if (array_diff(array_keys($this->all()), $allowed) !== []) {
            throw ValidationException::withMessages(['request' => ['Unsupported tackle fields.']]);
        }
    }
}
