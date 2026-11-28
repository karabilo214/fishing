<?php

declare(strict_types=1);

use Tests\TestCase;

uses(TestCase::class);

it('keeps private and public media on separate, non-served disks', function (): void {
    $private = config('filesystems.disks.media-private');
    $public = config('filesystems.disks.media-public');

    expect($private['root'])->not->toBe($public['root'])
        ->and($private['visibility'])->toBe('private')
        ->and($private['serve'])->toBeFalse()
        ->and($public['serve'])->toBeFalse();
});
