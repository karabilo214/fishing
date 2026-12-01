<?php

declare(strict_types=1);

namespace App\Modules\Weather\Http\Resources;

use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;
use stdClass;

/**
 * One official warning exactly as issued.
 *
 * @property stdClass $resource
 */
final class WeatherAlertResource extends JsonResource
{
    public function __construct(stdClass $row)
    {
        parent::__construct($row);
    }

    /** @return array<string, mixed> */
    public function toArray(Request $request): array
    {
        $row = $this->resource;
        /** @var array<string, array{headline: string|null, description: string|null, consequences: string|null, instruction: string|null}> $texts */
        $texts = json_decode(self::string($row->texts), true, 8, JSON_THROW_ON_ERROR);

        return [
            /** @var string */
            'provider' => self::string($row->provider_id),
            /** @var string Identifier given by the issuing service. */
            'source_id' => self::string($row->source_id),
            /** @var string Event code of the service, e.g. "wind", "gale", "trafficWeather". */
            'event' => self::string($row->event),
            /** @var string|null */
            'event_name' => self::nullable($row->event_name),
            /** @var 'minor'|'moderate'|'severe'|'extreme'|'unknown' CAP severity as issued. */
            'severity' => self::string($row->severity),
            /** @var string|null */
            'certainty' => self::nullable($row->certainty),
            /** @var string|null */
            'urgency' => self::nullable($row->urgency),
            /** @var 'green'|'yellow'|'orange'|'red'|null Colour level as issued. */
            'level' => self::nullable($row->level),
            /** @var string|null */
            'onset' => self::time($row->onset),
            /** @var string|null */
            'expires' => self::time($row->expires),
            /** @var string|null */
            'area_description' => self::nullable($row->area_description),
            /**
             * Official texts per language (ISO 639-1), unchanged.
             *
             * @var array<string, array{headline: string|null, description: string|null, consequences: string|null, instruction: string|null}>
             */
            'texts' => (object) $texts,
            /** @var string|null */
            'web' => self::nullable($row->web),
            /** @var string */
            'attribution' => self::string($row->attribution),
            /** @var string */
            'licence' => self::string($row->licence),
        ];
    }

    private static function string(mixed $value): string
    {
        return is_string($value) ? $value : '';
    }

    private static function nullable(mixed $value): ?string
    {
        return is_string($value) && $value !== '' ? $value : null;
    }

    private static function time(mixed $value): ?string
    {
        return is_string($value) && $value !== '' ? gmdate('Y-m-d\TH:i:s\Z', (int) strtotime($value)) : null;
    }
}
