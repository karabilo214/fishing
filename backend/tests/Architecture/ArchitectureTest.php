<?php

declare(strict_types=1);

/*
 * Architecture rules of the modular monolith (docs/ARCHITECTURE.md, spec §25).
 *
 * Module layout: app/Modules/<Module>/{Contracts,Domain,Application,Infrastructure,Http}.
 * Contracts is the only public surface of a module; everything else is internal.
 */

arch('PHP preset')->preset()->php();

arch('security preset')->preset()->security();

arch('application code declares strict types')
    ->expect('App')
    ->toUseStrictTypes();

arch('shared kernel does not depend on modules')
    ->expect('App\Shared')
    ->not->toUse('App\Modules');

foreach (modules() as $module) {
    $namespace = "App\\Modules\\{$module}";

    arch("{$module}: domain does not depend on application, delivery or infrastructure")
        ->expect("{$namespace}\\Domain")
        ->not->toUse([
            "{$namespace}\\Application",
            "{$namespace}\\Http",
            "{$namespace}\\Infrastructure",
            'Illuminate\Http',
        ]);

    arch("{$module}: application layer does not depend on HTTP delivery")
        ->expect("{$namespace}\\Application")
        ->not->toUse([
            "{$namespace}\\Http",
            'Illuminate\Http',
        ]);

    arch("{$module}: HTTP layer contains no direct database access")
        ->expect("{$namespace}\\Http")
        ->not->toUse('Illuminate\Support\Facades\DB');

    foreach (modules() as $other) {
        if ($other === $module) {
            continue;
        }

        $otherNamespace = "App\\Modules\\{$other}";

        arch("{$module}: uses only the public contracts of {$other}")
            ->expect($namespace)
            ->not->toUse([
                "{$otherNamespace}\\Domain",
                "{$otherNamespace}\\Application",
                "{$otherNamespace}\\Infrastructure",
                "{$otherNamespace}\\Http",
            ]);
    }
}
