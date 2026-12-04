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

final class DailyRecommendationRequest extends FormRequest
{
    public function authorize(): bool
    {
        $user = $this->user();
        return $user instanceof Authenticatable && AccountRequestScope::matches($this, ActorKey::identifier($user));
    }

    /** @return array<string, mixed> */
    public function rules(): array
    {
        return ['waterbody_id' => ['required', 'uuid'], 'date' => ['required', 'date_format:Y-m-d'],
            'timezone' => ['required', static function (string $attribute, mixed $value, Closure $fail): void {
                if (! IanaTimezone::accepts($value)) {
                    $fail('IANA timezone required.');
                }
            }], 'language' => ['required', Rule::in(Accounts::LOCALES)],
            'selected_point' => ['sometimes', 'required', 'array:latitude,longitude'],
            'selected_point.latitude' => ['required_with:selected_point', 'numeric', 'between:-90,90'],
            'selected_point.longitude' => ['required_with:selected_point', 'numeric', 'between:-180,180']];
    }

    /** @return list<Closure(Validator): void> */
    public function after(): array
    {
        return [function (Validator $validator): void {
            foreach (array_diff(array_keys($this->all()), ['waterbody_id', 'date', 'timezone', 'language', 'selected_point']) as $field) {
                $validator->errors()->add($field, 'Unsupported recommendation field.');
            }
        }];
    }

    /** @return array{waterbody_id: string, date: string, timezone: string, language: string, selected_point?: array{latitude: float, longitude: float}} */
    public function scope(): array
    {
        $scope = ['waterbody_id' => strtolower($this->string('waterbody_id')->toString()), 'date' => $this->string('date')->toString(),
            'timezone' => $this->string('timezone')->toString(), 'language' => $this->string('language')->toString()];
        if ($this->has('selected_point')) {
            $latitude = $this->float('selected_point.latitude');
            $longitude = $this->float('selected_point.longitude');
            $scope['selected_point'] = ['latitude' => $latitude === 0.0 ? 0.0 : $latitude, 'longitude' => $longitude === 0.0 ? 0.0 : $longitude];
        }
        return $scope;
    }
}
