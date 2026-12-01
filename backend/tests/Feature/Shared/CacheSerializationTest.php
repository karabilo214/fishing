<?php

declare(strict_types=1);

use Illuminate\Contracts\Cache\Repository;

it('serializes cached values and refuses objects, as Redis does in production', function (): void {
    $cache = app(Repository::class);
    $cache->put('probe', [new DateTimeImmutable('2026-12-01')], 60);

    expect($cache->get('probe')[0])->toBeInstanceOf(__PHP_Incomplete_Class::class);
});
