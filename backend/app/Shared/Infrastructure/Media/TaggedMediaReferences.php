<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Media;

use App\Shared\Contracts\Media\MediaReferences;
use App\Shared\Contracts\Media\MediaReferenceSource;
use Illuminate\Contracts\Container\Container;

final readonly class TaggedMediaReferences implements MediaReferences
{
    public function __construct(private Container $container, private \App\Shared\Contracts\Media\PrivateMedia $media) {}

    public function referenced(string $owner, array $ids, ?string $excludingType = null, ?string $excludingId = null): array
    {
        $referenced = [];
        /** @var iterable<MediaReferenceSource> $sources */
        $sources = $this->container->tagged(MediaReferenceSource::TAG);
        foreach ($sources as $source) {
            array_push($referenced, ...$source->referenced($owner, $ids, $excludingType, $excludingId));
        }
        return array_values(array_filter(array_intersect($ids, array_unique($referenced)), fn(string $id): bool => $this->media->owns($owner, $id)));
    }
}
