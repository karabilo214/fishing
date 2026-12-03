<?php

declare(strict_types=1);

namespace App\Shared\Contracts\CatalogueAdmin;

interface CatalogueAdministration
{
    /**
     * @return array<string,mixed> */
    public function metadata(): array;
    /** @param array<string,mixed> $filters
     * @return array<string,mixed> */
    public function species(array $filters): array;
    /**
     * @return array<string,mixed> */
    public function speciesDetail(string $id, ?string $sourceVersion = null): array;
    /** @param array<string,mixed> $filters
     * @return array<string,mixed> */
    public function drafts(array $filters): array;
    /**
     * @return array<string,mixed> */
    public function draft(string $id): array;
    /** @param array<string,mixed> $payload
     * @return array<string,mixed> */
    public function create(string $kind, ?string $scopeId, ?string $sourceVersion, ?string $baseActive, array $payload, string $reason): array;
    /** @param array<string,mixed> $payload
     * @return array<string,mixed> */
    public function update(string $id, int $baseVersion, array $payload, string $reason): array;
    /**
     * @return array<string,mixed> */
    public function publish(string $id, int $baseVersion, ?string $baseActive, string $reason): array;
    /**
     * @return array<string,mixed> */
    public function categories(): array;
    /** @param array<string,mixed> $filters
     * @return array<string,mixed> */
    public function models(array $filters, ?string $id = null): array;
}
