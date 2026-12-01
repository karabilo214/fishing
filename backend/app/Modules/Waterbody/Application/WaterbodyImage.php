<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use stdClass;

/** The picture of a waterbody with what its licence requires to be shown. */
final readonly class WaterbodyImage
{
    public function __construct(
        public string $kind,
        public string $sha256,
        public int $width,
        public int $height,
        public string $source,
        public ?string $author,
        public string $licence,
        public ?string $licenceUrl,
        public string $attribution,
        public ?string $capturedOn,
    ) {}

    public static function fromRow(stdClass $row): ?self
    {
        $kind = $row->image_kind ?? null;
        if (! is_string($kind) || ! is_string($row->image_sha256 ?? null) || ! is_string($row->image_licence ?? null)
            || ! is_string($row->image_attribution ?? null) || ! is_string($row->image_source ?? null)) {
            return null;
        }

        return new self(
            $kind,
            $row->image_sha256,
            is_numeric($row->image_width ?? null) ? (int) $row->image_width : 0,
            is_numeric($row->image_height ?? null) ? (int) $row->image_height : 0,
            $row->image_source,
            is_string($row->image_author ?? null) ? $row->image_author : null,
            $row->image_licence,
            is_string($row->image_licence_url ?? null) ? $row->image_licence_url : null,
            $row->image_attribution,
            is_string($row->image_captured_on ?? null) ? $row->image_captured_on : null,
        );
    }
}
