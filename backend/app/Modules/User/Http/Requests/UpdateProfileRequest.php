<?php

declare(strict_types=1);

namespace App\Modules\User\Http\Requests;

use App\Modules\Auth\Contracts\Accounts;
use App\Modules\User\Application\ProfileService;
use App\Modules\User\Domain\Enums\DistanceUnit;
use App\Modules\User\Domain\Enums\Experience;
use App\Modules\User\Domain\Enums\FishingFrom;
use App\Modules\User\Domain\Enums\FishingMethod;
use App\Modules\User\Domain\Enums\LengthUnit;
use App\Modules\User\Domain\Enums\PressureUnit;
use App\Modules\User\Domain\Enums\SpeedUnit;
use App\Modules\User\Domain\Enums\TemperatureUnit;
use App\Modules\User\Domain\Enums\WeightUnit;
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
    public const array UNITS = [
        'length' => LengthUnit::class,
        'distance' => DistanceUnit::class,
        'weight' => WeightUnit::class,
        'temperature' => TemperatureUnit::class,
        'speed' => SpeedUnit::class,
        'pressure' => PressureUnit::class,
    ];

    /**
     * @return array<string, list<string|ValidationRule|Enum|In>>
     */
    public function rules(): array
    {
        $rules = [
            // Letters of any script, digits, spaces, dot, underscore and hyphen.
            'nickname' => ['sometimes', 'nullable', 'string', 'min:2', 'max:32', 'regex:/^[\pL\pN][\pL\pN ._-]*$/u'],
            'country_code' => ['sometimes', 'nullable', 'string', 'size:2', 'regex:/^[A-Z]{2}$/'],
            'experience' => ['sometimes', 'nullable', Rule::enum(Experience::class)],
            'fishing_from' => ['sometimes', 'nullable', Rule::enum(FishingFrom::class)],
            'fishing_methods' => ['sometimes', 'array', 'max:' . count(FishingMethod::cases())],
            'fishing_methods.*' => ['distinct', Rule::enum(FishingMethod::class)],
            'locale' => ['sometimes', 'string', Rule::in(Accounts::LOCALES)],
            'units' => ['sometimes', 'array:' . implode(',', array_keys(self::UNITS))],
        ];

        foreach (self::UNITS as $key => $enum) {
            $rules["units.{$key}"] = ['sometimes', Rule::enum($enum)];
        }

        return $rules;
    }

    protected function prepareForValidation(): void
    {
        foreach (['nickname', 'country_code'] as $field) {
            $value = $this->input($field);

            if (is_string($value)) {
                $value = trim($value);
                $this->merge([$field => $value === '' ? null : ($field === 'country_code' ? strtoupper($value) : $value)]);
            }
        }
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
