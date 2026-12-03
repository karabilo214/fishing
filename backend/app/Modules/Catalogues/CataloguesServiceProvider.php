<?php

declare(strict_types=1);

namespace App\Modules\Catalogues;

use App\Shared\Infrastructure\Modules\ModuleServiceProvider;

final class CataloguesServiceProvider extends ModuleServiceProvider
{
    public function register(): void
    {
        $this->app->bind(\App\Shared\Contracts\CatalogueAdmin\PublishedCatalogues::class, Application\PublishedCatalogueReader::class);
        $this->app->bind(\App\Shared\Contracts\CatalogueAdmin\CatalogueAdministration::class, Application\Administration::class);
    }
}
