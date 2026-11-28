<?php

declare(strict_types=1);

use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

pest()->extend(TestCase::class)
    ->use(RefreshDatabase::class)
    ->in('Feature');

/**
 * Names of all backend modules (directories under app/Modules).
 *
 * @return list<string>
 */
function modules(): array
{
    $directories = glob(dirname(__DIR__) . '/app/Modules/*', GLOB_ONLYDIR) ?: [];

    return array_map(basename(...), $directories);
}
