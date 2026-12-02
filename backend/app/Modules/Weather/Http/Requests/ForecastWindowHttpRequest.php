<?php

declare(strict_types=1);

namespace App\Modules\Weather\Http\Requests;

use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Recommendation\IanaTimezone;
use App\Shared\Contracts\Weather\ForecastWindowRequest;
use Closure;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Validator;
use LogicException;

final class ForecastWindowHttpRequest extends FormRequest
{
    /** @return array<string, list<string|Closure>> */
    public function rules(): array
    {
        $utc = static function (string $attribute, mixed $value, Closure $fail): void {
            if (ForecastWindowRequest::parseUtc($value) === null) {
                $fail('A valid explicit UTC timestamp is required.');
            }
        };

        return [
            'lat' => ['required', 'numeric', 'between:-90,90'],
            'lon' => ['required', 'numeric', 'between:-180,180'],
            'start_at' => ['required', 'string', $utc],
            'end_at' => ['required', 'string', $utc],
            'timezone' => ['required', 'string', static function (string $attribute, mixed $value, Closure $fail): void {
                if (! is_string($value) || IanaTimezone::resolve($value) === null) {
                    $fail('A valid IANA timezone is required.');
                }
            }],
        ];
    }

    /** @return list<Closure(Validator):void> */
    public function after(): array
    {
        return [function (Validator $validator): void {
            $start = ForecastWindowRequest::parseUtc($this->input('start_at'));
            $end = ForecastWindowRequest::parseUtc($this->input('end_at'));
            if ($start !== null && $end !== null && $end <= $start) {
                $validator->errors()->add('end_at', 'The end must follow the start.');
            }
        }];
    }

    public function window(): ForecastWindowRequest
    {
        $start = ForecastWindowRequest::parseUtc($this->validated('start_at'));
        $end = ForecastWindowRequest::parseUtc($this->validated('end_at'));
        $zone = $this->validated('timezone');
        $lat = $this->validated('lat');
        $lon = $this->validated('lon');
        if ($start === null || $end === null || ! is_string($zone) || ! is_numeric($lat) || ! is_numeric($lon)) {
            throw new LogicException('Validated forecast window is invalid.');
        }

        return new ForecastWindowRequest(new GeoPoint((float) $lat, (float) $lon), $start, $end, $zone);
    }
}
