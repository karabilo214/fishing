<?php

declare(strict_types=1);

use Illuminate\Support\Facades\DB;

it('runs tests against PostgreSQL', function (): void {
    expect(DB::connection()->getDriverName())->toBe('pgsql')
        ->and(DB::connection()->getDatabaseName())->toBe('fishing_testing');
});

it('has the PostGIS extension available', function (): void {
    $distance = DB::selectOne(
        "SELECT ST_Distance('SRID=4326;POINT(0 0)'::geography, 'SRID=4326;POINT(0 1)'::geography) AS meters",
    );

    // One degree of latitude at the equator is ~110.6 km.
    expect($distance->meters)->toBeGreaterThan(110_000)->toBeLessThan(111_000);
});
