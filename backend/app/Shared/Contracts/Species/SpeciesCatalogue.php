<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Species;

/** Taxonomy and names only: never a confirmation of presence, legality or measurements. */
interface SpeciesCatalogue
{
    /** Internal source catalogue metadata for authorized editorial management, not biological approval.
     * @return array<string,mixed>
     */
    public function sourceMetadata(?string $version = null): array;
    /** @return list<TaxonMetadata> */
    public function sourcePage(string $version, ?string $after, int $limit = 500): array;
    /**
     * @param list<string> $additionalIds
     * @return list<TaxonMetadata>
     */
    public function searchSource(string $version, string $query, ?string $after, int $limit, array $additionalIds = []): array;
    public function sourceFind(string $id, string $version): ?TaxonMetadata;
    public function currentVersion(): string;
    public function findScientificName(string $scientificName, string $version): ?TaxonMetadata;
    public function find(string $id, ?string $version = null): ?TaxonMetadata;
}
