<?php

declare(strict_types=1);

namespace App\Modules\Species\Http\Requests;

use App\Shared\Infrastructure\Http\AccountRequestScope;
use App\Shared\Security\ActorKey;
use Closure;
use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\ValidationException;

final class RecognizeFishRequest extends FormRequest
{
    public function authorize(): bool
    {
        $user = $this->user();
        return $user instanceof Authenticatable && AccountRequestScope::matches($this, ActorKey::identifier($user));
    }
    /** @return array<string,mixed> */
    public function rules(): array
    {
        return ['media_id' => ['required','uuid'],'language' => ['required','in:en,de,ru,uk'],'reference' => ['nullable','array:description,length_m'],'reference.description' => ['required_with:reference','string','max:255'], 'reference.length_m' => ['required_with:reference','numeric','gt:0',static function (string $attribute, mixed $value, Closure $fail): void {
            if (!is_numeric($value) || !is_finite((float) $value)) {
                $fail('Invalid reference length.');
            }
        }]];
    }
    protected function passedValidation(): void
    {
        if (array_diff(array_keys($this->all()), ['media_id','language','reference']) !== []) {
            throw ValidationException::withMessages(['request' => ['Unsupported recognition fields.']]);
        }
        $reference = $this->input('reference');
        if ($reference !== null) {
            if (!is_array($reference)) {
                throw ValidationException::withMessages(['reference' => ['Invalid reference.']]);
            }
            $keys = array_keys($reference);
            sort($keys);
            if ($keys !== ['description','length_m'] || !is_string($reference['description'] ?? null) || trim($reference['description']) === '' || !is_numeric($reference['length_m'] ?? null) || !is_finite((float) $reference['length_m']) || (float) $reference['length_m'] <= 0) {
                throw ValidationException::withMessages(['reference' => ['Complete positive reference required.']]);
            }
        }
        $description = $this->input('reference.description');
        if (is_string($description) && str_contains($description, "\0")) {
            throw ValidationException::withMessages(['reference.description' => ['Invalid reference description.']]);
        }
    }
    /** @return array{description:string,length_m:float}|null */
    public function reference(): ?array
    {
        if ($this->input('reference') === null) {
            return null;
        }
        return ['description' => $this->string('reference.description')->toString(),'length_m' => $this->float('reference.length_m')];
    }
}
