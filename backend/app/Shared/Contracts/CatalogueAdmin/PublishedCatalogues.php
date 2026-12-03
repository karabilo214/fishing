<?php

declare(strict_types=1);

namespace App\Shared\Contracts\CatalogueAdmin;

/** Published content only; no mutation, provider requests or automatic measurement selection. */
interface PublishedCatalogues
{
    public function speciesVersion(): ?string;
    public function sourceVersion(string $version): ?string;
    /** @return array<string,mixed>|null */
    public function speciesMetadata(?string $version = null): ?array;
    /** @return array{data:list<array<string,mixed>>,next_after:?string} */
    public function speciesPage(string $version, ?string $after): array;
    /** @return array<string,mixed>|null */
    public function speciesTaxon(string $id, string $version): ?array;
    /** @return array<string,mixed>|null */
    public function categories(?string $version = null): ?array;
}
