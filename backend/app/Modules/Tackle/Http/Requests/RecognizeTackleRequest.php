<?php

declare(strict_types=1);

namespace App\Modules\Tackle\Http\Requests;

use App\Shared\Infrastructure\Http\AccountRequestScope;
use App\Shared\Security\ActorKey;
use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\ValidationException;

final class RecognizeTackleRequest extends FormRequest
{
    public function authorize(): bool
    {
        $user = $this->user();
        return $user instanceof Authenticatable && AccountRequestScope::matches($this, ActorKey::identifier($user));
    }
    /** @return array<string,list<string>> */
    public function rules(): array
    {
        return ['media_id' => ['required', 'uuid'], 'language' => ['required', 'in:en,de,ru,uk']];
    }
    protected function passedValidation(): void
    {
        if (array_diff(array_keys($this->all()), ['media_id', 'language']) !== []) {
            throw ValidationException::withMessages(['request' => ['Unsupported recognition fields.']]);
        }
    }
}
