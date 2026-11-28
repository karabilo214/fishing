<?php

declare(strict_types=1);

namespace App\Modules\User\Application;

use App\Modules\User\Domain\Enums\DistanceUnit;
use App\Modules\User\Domain\Enums\Experience;
use App\Modules\User\Domain\Enums\FishingFrom;
use App\Modules\User\Domain\Enums\FishingMethod;
use App\Modules\User\Domain\Enums\LengthUnit;
use App\Modules\User\Domain\Enums\PressureUnit;
use App\Modules\User\Domain\Enums\SpeedUnit;
use App\Modules\User\Domain\Enums\TemperatureUnit;
use App\Modules\User\Domain\Enums\WeightUnit;
use Illuminate\Validation\Rule;
use Illuminate\Validation\Rules\Enum;

/**
 * Validation rules for profile data, shared by the REST endpoint and synchronisation.
 */
final class ProfileRules
{
    /** API unit key => enum. */
    public const array UNITS = [
        'length' => LengthUnit::class,
        'distance' => DistanceUnit::class,
        'weight' => WeightUnit::class,
        'temperature' => TemperatureUnit::class,
        'speed' => SpeedUnit::class,
        'pressure' => PressureUnit::class,
    ];

    /**
     * @return array<string, list<string|Enum>>
     */
    public static function profile(): array
    {
        return [
            // Letters of any script, digits, spaces, dot, underscore and hyphen.
            'nickname' => ['sometimes', 'nullable', 'string', 'min:2', 'max:32', 'regex:/^[\pL\pN][\pL\pN ._-]*$/u'],
            'country_code' => ['sometimes', 'nullable', 'string', 'size:2', 'regex:/^[A-Z]{2}$/'],
            'experience' => ['sometimes', 'nullable', Rule::enum(Experience::class)],
            'fishing_from' => ['sometimes', 'nullable', Rule::enum(FishingFrom::class)],
            'fishing_methods' => ['sometimes', 'array', 'max:' . count(FishingMethod::cases())],
            'fishing_methods.*' => ['distinct', Rule::enum(FishingMethod::class)],
        ];
    }

    /**
     * Rules for a units map ("length" => "m", ...), keys prefixed with $prefix.
     *
     * @return array<string, list<string|Enum>>
     */
    public static function units(string $prefix = ''): array
    {
        $rules = [];

        if ($prefix !== '') {
            $rules[rtrim($prefix, '.')] = ['sometimes', 'array:' . implode(',', array_keys(self::UNITS))];
        }

        foreach (self::UNITS as $key => $enum) {
            $rules[$prefix . $key] = ['sometimes', Rule::enum($enum)];
        }

        return $rules;
    }

    /**
     * Trims text fields, turns "" into null and upper-cases the country code.
     *
     * @param  array<string, mixed>  $data
     * @return array<string, mixed>
     */
    public static function normalise(array $data): array
    {
        foreach (['nickname', 'country_code'] as $field) {
            if (isset($data[$field]) && is_string($data[$field])) {
                $value = trim($data[$field]);
                $data[$field] = $value === '' ? null : ($field === 'country_code' ? strtoupper($value) : $value);
            }
        }

        return $data;
    }
}
