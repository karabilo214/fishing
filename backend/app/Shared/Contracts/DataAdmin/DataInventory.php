<?php

declare(strict_types=1);

namespace App\Shared\Contracts\DataAdmin;

/**
 * What a module holds of imported open data, for the admin panel (roadmap 2.5.2):
 * sections with counts and the datasets with their provenance.
 */
interface DataInventory
{
    /** Container tag of every module's inventory. */
    public const string TAG = 'data.inventory';

    /**
     * @return list<array{section: string, figures: array<string, int|float|string|null>, datasets: list<array<string, int|float|string|bool|null>>}>
     */
    public function inventory(): array;
}
