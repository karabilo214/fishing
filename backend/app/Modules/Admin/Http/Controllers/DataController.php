<?php

declare(strict_types=1);

namespace App\Modules\Admin\Http\Controllers;

use App\Shared\Contracts\DataAdmin\DataInventory;
use Illuminate\Contracts\Container\Container;
use Illuminate\Http\JsonResponse;

/**
 * Imported open data in the admin panel (roadmap 2.5.2): waterbodies and their names,
 * depth datasets, pictures, weather warnings and original forecast values.
 */
final readonly class DataController
{
    public function __construct(private Container $container) {}

    public function index(): JsonResponse
    {
        $sections = [];
        foreach ($this->container->tagged(DataInventory::TAG) as $inventory) {
            if ($inventory instanceof DataInventory) {
                array_push($sections, ...$inventory->inventory());
            }
        }

        return new JsonResponse([/** @var list<array{section:string,figures:array<string,int|float|string|null>,datasets:list<array<string,int|float|string|bool|null>>}> */ 'data' => $sections]);
    }
}
