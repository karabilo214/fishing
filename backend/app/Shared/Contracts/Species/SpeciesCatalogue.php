<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Species;

/** Taxonomy and names only: never a confirmation of presence, legality or measurements. */
interface SpeciesCatalogue
{
    public function currentVersion(): string;
    public function findScientificName(string $scientificName, string $version): ?TaxonMetadata;
    public function find(string $id, ?string $version = null): ?TaxonMetadata;
}
