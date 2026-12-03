<?php

declare(strict_types=1);

namespace App\Modules\Tackle\Http\Controllers;

use App\Shared\Contracts\CatalogueAdmin\PublishedCatalogues;
use App\Shared\Contracts\CatalogueAdmin\TackleCatalogueSource;
use Illuminate\Http\JsonResponse;

final readonly class CategoryCatalogueController
{
    public function __construct(private PublishedCatalogues $published, private TackleCatalogueSource $source) {}
    public function __invoke(): JsonResponse
    {
        $base = $this->source->get();
        $current = $this->published->categories();
        return new JsonResponse(['data' => ['schema_version' => 'tackle-catalog/v2','version' => $current['version'] ?? null,'published_at' => $current['published_at'] ?? null,'categories' => $current['categories'] ?? array_map(static fn(array $row, int $position): array => [...$row,'position' => $position], $base['data'], array_keys($base['data'])),'fields' => $base['fields']]]);
    }
}
