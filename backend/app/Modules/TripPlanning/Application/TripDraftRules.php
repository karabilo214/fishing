<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Application;

use App\Shared\Contracts\Recommendation\IanaTimezone;
use Closure;

final class TripDraftRules
{
    /** @return array<string,list<string|Closure>> */
    public static function rules(): array
    {
        $zone = static function (string $attribute, mixed $value, Closure $fail): void {
            if (! is_string($value) || IanaTimezone::resolve($value) === null) {
                $fail('A named IANA timezone is required.');
            }
        };
        $rules = [
            'departure_date' => ['sometimes', 'nullable', 'date_format:Y-m-d'],
            'planned_travel_seconds' => ['sometimes', 'nullable', 'integer', 'min:0'],
            'stay' => ['sometimes', 'nullable', 'array:start_date,end_exclusive_date'],
            'stay.start_date' => ['required_with:stay.end_exclusive_date', 'date_format:Y-m-d'],
            'stay.end_exclusive_date' => ['required_with:stay.start_date', 'date_format:Y-m-d', 'after:stay.start_date'],
        ];
        foreach (['origin', 'destination'] as $place) {
            $rules[$place] = ['sometimes', 'nullable', 'array:latitude,longitude,timezone,label,source_id,source_record_id,attribution,selection,label_kind'];
            $rules[$place . '.latitude'] = ['required_with:' . $place, 'numeric', 'between:-90,90'];
            $rules[$place . '.longitude'] = ['required_with:' . $place, 'numeric', 'between:-180,180'];
            $rules[$place . '.timezone'] = ['sometimes', 'nullable', 'string', $zone];
            foreach (['label', 'source_id', 'source_record_id', 'attribution', 'selection', 'label_kind'] as $field) {
                $rules[$place . '.' . $field] = ['sometimes', 'nullable', 'string'];
            }
        }

        return $rules;
    }

    /** @param array<string,mixed> $draft
     * @return array<string,mixed>
     */
    public static function normalise(array $draft): array
    {

        if (is_numeric($draft['planned_travel_seconds'] ?? null)) {
            $draft['planned_travel_seconds'] = (int) $draft['planned_travel_seconds'];
        }
        foreach (['origin', 'destination'] as $place) {
            if (is_array($draft[$place] ?? null) && is_numeric($draft[$place]['latitude'] ?? null) && is_numeric($draft[$place]['longitude'] ?? null)) {
                $draft[$place]['latitude'] = (float) $draft[$place]['latitude'];
                $draft[$place]['longitude'] = (float) $draft[$place]['longitude'];
            }
        }

        return $draft;
    }
}
