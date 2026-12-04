<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Application\NoBite;

use Illuminate\Support\Str;
use Illuminate\Validation\ValidationException;

/** Current user-selected forecast context, distinct from immutable session history. */
final class NoBiteScope
{
    /** @param array<string,mixed> $context
     * @return array<string,mixed>
     */
    public static function normalize(array $context): array
    {
        if ($context === []) {
            return [];
        }
        $body = $context['waterbody_id'] ?? null;
        $point = $context['selected_point'] ?? null;
        if (array_diff(array_keys($context), ['waterbody_id', 'selected_point']) !== []
            || $body !== null && (!is_string($body) || !Str::isUuid($body))) {
            throw ValidationException::withMessages(['context' => ['Invalid fishing context.']]);
        }
        $selected = null;
        if ($point !== null) {
            if (!is_array($point) || array_diff(array_keys($point), ['latitude', 'longitude']) !== []) {
                throw ValidationException::withMessages(['context' => ['Invalid fishing point.']]);
            }
            $lat = $point['latitude'] ?? null;
            $lon = $point['longitude'] ?? null;
            if (!is_numeric($lat) || !is_numeric($lon)
                || !is_finite((float) $lat) || !is_finite((float) $lon)
                || abs((float) $lat) > 90 || abs((float) $lon) > 180) {
                throw ValidationException::withMessages(['context' => ['Invalid fishing point.']]);
            }
            $lat = (float) $lat;
            $lon = (float) $lon;
            $selected = ['latitude' => $lat === 0.0 ? 0.0 : $lat, 'longitude' => $lon === 0.0 ? 0.0 : $lon];
        }
        return ['waterbody_id' => is_string($body) ? strtolower($body) : null, 'selected_point' => $selected];
    }
    /** @param array<string,mixed> $context */
    public static function digest(array $context): string
    {
        return hash('sha256', json_encode(self::normalize($context), JSON_THROW_ON_ERROR));
    }
}
