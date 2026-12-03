<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use stdClass;
use UnexpectedValueException;

/** Typed read model of one waterbody row. */
final readonly class WaterbodyView
{
    /**
     * @param array<string, mixed>|null $geometry
     * @param array<string,array{name:string,source:array{id:string,record:string,licence:string,attribution:string}}> $localizedNames
     * @param array<string, mixed>|null $outlinePreview
     */
    public function __construct(
        public string $id,
        public string $source,
        public string $sourceId,
        public ?string $name,
        public ?string $nameSource,
        public ?string $countryCode,
        public string $kind,
        public ?float $areaM2,
        public ?float $shoreLengthM,
        public ?float $volumeM3,
        public ?string $volumeStatus,
        public ?float $depthAvgM,
        public ?string $depthAvgStatus,
        public ?float $elevationM,
        public float $centroidLatitude,
        public float $centroidLongitude,
        public ?float $distanceM,
        public ?array $geometry,
        public ?array $outlinePreview = null,
        public ?WaterbodyImage $image = null,
        public array $localizedNames = [],
        public ?WaterbodyAutoBoundary $autoCompletionBoundary = null,
    ) {}

    public static function fromRow(stdClass $row): self
    {
        $geometry = null;
        if (isset($row->geometry) && is_string($row->geometry)) {
            $decoded = json_decode($row->geometry, true, 512, JSON_THROW_ON_ERROR);
            /** @var array<string, mixed>|null $geometry */
            $geometry = is_array($decoded) ? $decoded : null;
        }

        /** @var array<string,array{name:string,source:array{id:string,record:string,licence:string,attribution:string}}> $localized */
        $localized = self::json($row->localized_names ?? null) ?? [];
        return new self(
            self::string($row->id),
            self::string($row->source),
            self::string($row->source_id),
            self::optionalString($row->name),
            self::optionalString($row->name_source ?? null),
            self::optionalString($row->country_code),
            self::string($row->kind),
            self::optionalFloat($row->area_m2),
            self::optionalFloat($row->shore_length_m),
            self::optionalFloat($row->volume_m3),
            self::optionalString($row->volume_status),
            self::optionalFloat($row->depth_avg_m),
            self::optionalString($row->depth_avg_status),
            self::optionalFloat($row->elevation_m),
            self::float($row->centroid_lat),
            self::float($row->centroid_lon),
            self::optionalFloat($row->distance_m ?? null),
            $geometry,
            self::json($row->outline_preview ?? null),
            WaterbodyImage::fromRow($row),
            $localized,
            property_exists($row, 'auto_boundary_geometry_json')
                ? WaterbodyAutoBoundary::fromStoredContour(
                    self::string($row->id),
                    self::string($row->kind),
                    self::string($row->source),
                    self::string($row->source_id),
                    self::optionalString($row->auto_boundary_geometry_json),
                )
                : null,
        );
    }

    /** @return array<string, mixed>|null */
    private static function json(mixed $value): ?array
    {
        if (! is_string($value)) {
            return null;
        }
        $decoded = json_decode($value, true, 512, JSON_THROW_ON_ERROR);
        /** @var array<string, mixed>|null */
        return is_array($decoded) ? $decoded : null;
    }

    private static function string(mixed $value): string
    {
        return is_string($value) ? trim($value) : throw new UnexpectedValueException('Text column expected.');
    }

    private static function optionalString(mixed $value): ?string
    {
        return is_string($value) && trim($value) !== '' ? trim($value) : null;
    }

    private static function float(mixed $value): float
    {
        return is_numeric($value) ? (float) $value : throw new UnexpectedValueException('Numeric column expected.');
    }

    private static function optionalFloat(mixed $value): ?float
    {
        return is_numeric($value) ? (float) $value : null;
    }
}
