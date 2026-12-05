<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Http\Requests;

use App\Shared\Infrastructure\Http\AccountRequestScope;
use App\Shared\Security\ActorKey;
use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\ValidationException;

final class NoBiteRequest extends FormRequest
{
    public function authorize(): bool
    {
        $user = $this->user();
        return $user instanceof Authenticatable && AccountRequestScope::matches($this, ActorKey::identifier($user));
    }
    /** @return array<string,list<string>> */
    public function rules(): array
    {
        return ['language' => ['required', 'in:en,de,ru,uk'],
            'context' => ['sometimes', 'array:waterbody_id,selected_point,target_species'],
            'context.waterbody_id' => ['sometimes', 'nullable', 'uuid'],
            'context.target_species' => ['sometimes', 'string', 'regex:/^[A-Z][a-z]{1,40} [a-z]{1,40}$/D'],
            'context.selected_point' => ['sometimes', 'nullable', 'array:latitude,longitude'],
            'context.selected_point.latitude' => ['required_with:context.selected_point', 'numeric', 'between:-90,90'],
            'context.selected_point.longitude' => ['required_with:context.selected_point', 'numeric', 'between:-180,180']];
    }
    protected function passedValidation(): void
    {
        if (array_diff(array_keys($this->all()), ['language', 'context']) !== []) {
            throw ValidationException::withMessages(['request' => ['Unsupported analysis fields.']]);
        }
    }
}
