<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Http\Requests;

use App\Modules\Auth\Contracts\Accounts;
use App\Shared\Contracts\Recommendation\IanaTimezone;
use App\Shared\Infrastructure\Http\AccountRequestScope;
use App\Shared\Security\ActorKey;
use Closure;
use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;
use Illuminate\Validation\Validator;
use LogicException;

final class WaterbodyRankingRequest extends FormRequest
{
    public function authorize(): bool
    {
        $user = $this->user();
        return $user instanceof Authenticatable && AccountRequestScope::matches($this, ActorKey::identifier($user));
    }

    /** @return array<string, mixed> */
    public function rules(): array
    {
        return ['waterbody_ids' => ['required', 'array', 'min:1', 'max:64'], 'waterbody_ids.*' => ['required', 'uuid', 'distinct:ignore_case'], 'date' => ['required', 'date_format:Y-m-d'],
            'timezone' => ['required', static function (string $attribute, mixed $value, Closure $fail): void {
                if (! IanaTimezone::accepts($value)) {
                    $fail('IANA timezone required.');
                }
            }], 'language' => ['required', Rule::in(Accounts::LOCALES)]];
    }

    /** @return list<Closure(Validator): void> */
    public function after(): array
    {
        return [function (Validator $validator): void {
            foreach (array_diff(array_keys($this->all()), ['waterbody_ids', 'date', 'timezone', 'language']) as $field) {
                $validator->errors()->add($field, 'Unsupported recommendation field.');
            }
        }];
    }

    /** @return array{waterbody_ids: list<string>, date: string, timezone: string, language: string} */
    public function scope(): array
    {
        $ids = $this->validated('waterbody_ids');
        if (! is_array($ids)) {
            throw new LogicException('Validated waterbody list required.');
        }
        $ids = array_values(array_map(static fn(mixed $id): string => strtolower(is_string($id) ? $id : ''), $ids));
        sort($ids);
        return ['waterbody_ids' => $ids, 'date' => $this->string('date')->toString(),
            'timezone' => $this->string('timezone')->toString(), 'language' => $this->string('language')->toString()];
    }
}
