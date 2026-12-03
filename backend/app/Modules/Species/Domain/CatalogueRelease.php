<?php

declare(strict_types=1);

namespace App\Modules\Species\Domain;

final readonly class CatalogueRelease
{
    /** @param list<array<string,?string>> $sources */
    public function __construct(public string $version, public int $count, public int $canonicalBytes, public int $canonicalGzipBytes, public string $publishedAt, public array $sources) {}
}
