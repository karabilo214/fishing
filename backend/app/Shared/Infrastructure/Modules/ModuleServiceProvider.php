<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Modules;

use Illuminate\Support\Facades\Route;
use Illuminate\Support\ServiceProvider;
use Illuminate\Support\Str;
use ReflectionClass;

/**
 * Base service provider for a backend module.
 *
 * A module provider lives in the module root (app/Modules/<Module>/<Module>ServiceProvider.php)
 * and picks up resources by convention:
 *  - Http/routes.php                       — API routes, mounted under /api/v1 with the "api" middleware group;
 *  - Infrastructure/Database/Migrations    — database migrations;
 *  - Resources/lang                        — translations, namespace = snake_case module name ("auth::messages.key").
 */
abstract class ModuleServiceProvider extends ServiceProvider
{
    public const string API_PREFIX = 'api/v1';

    public function boot(): void
    {
        $this->bootRoutes();
        $this->bootMigrations();
        $this->bootTranslations();
    }

    protected function modulePath(string $path = ''): string
    {
        $root = dirname((string) (new ReflectionClass(static::class))->getFileName());

        return $path === '' ? $root : $root . DIRECTORY_SEPARATOR . $path;
    }

    private function bootRoutes(): void
    {
        $routes = $this->modulePath('Http/routes.php');

        if ($this->app->routesAreCached() || ! is_file($routes)) {
            return;
        }

        Route::middleware($this->routeMiddleware())
            ->prefix($this->routePrefix())
            ->group($routes);
    }

    /**
     * URL prefix of the module's routes. The admin panel uses its own API.
     */
    protected function routePrefix(): string
    {
        return self::API_PREFIX;
    }

    /**
     * @return list<string>
     */
    protected function routeMiddleware(): array
    {
        return ['api'];
    }

    private function bootTranslations(): void
    {
        $translations = $this->modulePath('Resources/lang');

        if (is_dir($translations)) {
            $this->loadTranslationsFrom($translations, Str::snake(basename($this->modulePath())));
        }
    }

    private function bootMigrations(): void
    {
        $migrations = $this->modulePath('Infrastructure/Database/Migrations');

        if (is_dir($migrations)) {
            $this->loadMigrationsFrom($migrations);
        }
    }
}
