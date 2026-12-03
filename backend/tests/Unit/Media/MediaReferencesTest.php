<?php

declare(strict_types=1);

namespace Tests\Unit\Media;

use App\Shared\Contracts\Media\MediaReferenceSource;
use App\Shared\Contracts\Media\PrivateMedia;
use App\Shared\Infrastructure\Media\TaggedMediaReferences;
use Illuminate\Container\Container;
use Mockery;
use PHPUnit\Framework\TestCase;

final class MediaReferencesTest extends TestCase
{
    public function test_tagged_owned_reference_protects_only_requested_owned_photos(): void
    {
        $container = new Container();
        $source = new class implements MediaReferenceSource {
            public function referenced(string $owner, array $ids, ?string $excludingType = null, ?string $excludingId = null): array
            {
                return $owner === 'owner' ? ['photo', 'foreign', 'not-requested'] : [];
            }
        };
        $container->instance('synthetic.source', $source);
        $container->tag(['synthetic.source'], MediaReferenceSource::TAG);
        $media = Mockery::mock(PrivateMedia::class);
        $media->shouldReceive('owns')->with('owner', 'photo')->once()->andReturnTrue();
        $media->shouldReceive('owns')->with('owner', 'foreign')->once()->andReturnFalse();
        $registry = new TaggedMediaReferences($container, $media);
        self::assertSame(['photo'], $registry->referenced('owner', ['photo', 'foreign'], 'tackle', 'gear'));
        self::assertSame([], $registry->referenced('other', ['photo'], 'tackle', 'gear'));
        Mockery::close();
    }

    public function test_no_sources_means_no_other_owned_reference(): void
    {
        $registry = new TaggedMediaReferences(new Container(), Mockery::mock(PrivateMedia::class));
        self::assertSame([], $registry->referenced('owner', ['photo']));
        Mockery::close();
    }
}
