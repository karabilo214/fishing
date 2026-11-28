<?php

declare(strict_types=1);

namespace App\Modules\User\Http\Requests;

use App\Modules\Auth\Contracts\Accounts;
use App\Modules\User\Application\ProfileRules;
use App\Modules\User\Application\ProfileService;
use Illuminate\Contracts\Validation\ValidationRule;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;
use Illuminate\Validation\Rules\Enum;
use Illuminate\Validation\Rules\In;

/**
 * Partial update: send only the fields that change; null clears an optional field.
 */
final class UpdateProfileRequest extends FormRequest
{
    /**
     * @return array<string, list<string|ValidationRule|Enum|In>>
     */
    public function rules(): array
    {
        return [
            ...ProfileRules::profile(),
            'locale' => ['sometimes', 'string', Rule::in(Accounts::LOCALES)],
            ...ProfileRules::units('units.'),
        ];
    }

    protected function prepareForValidation(): void
    {
        /** @var array<string, mixed> $input */
        $input = $this->only(['nickname', 'country_code']);
        $this->merge(ProfileRules::normalise($input));
    }

    /**
     * @return array<string, mixed>
     */
    public function profileChanges(): array
    {
        return array_intersect_key($this->validated(), array_flip(ProfileService::PROFILE_FIELDS));
    }

    /**
     * @return array<string, string>
     */
    public function unitChanges(): array
    {
        /** @var array<string, string> $units */
        $units = $this->validated('units', []);
        $changes = [];

        foreach ($units as $key => $value) {
            $changes["{$key}_unit"] = $value;
        }

        return $changes;
    }

    public function localeChange(): ?string
    {
        return $this->has('locale') ? $this->string('locale')->toString() : null;
    }
}
