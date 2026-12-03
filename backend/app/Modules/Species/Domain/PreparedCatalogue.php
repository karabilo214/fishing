<?php

declare(strict_types=1);

namespace App\Modules\Species\Domain;

use Generator;
use LogicException;
use PDO;

/** Private temporary normalized stage; never writes to the supplied research artifact. */
final readonly class PreparedCatalogue
{
    /** @param list<array<string,?string>> $sources
     * @param array<string,mixed> $report */
    public function __construct(public PDO $database, public string $path, public string $version, public int $count, public array $sources, public array $report, public string $sourceSha256, public string $reportSha256, public int $canonicalBytes, public int $canonicalGzipBytes) {}
    /** @return Generator<int,array{id:string,scientific_name:string,payload:string}> */
    public function entries(): Generator
    {
        $statement = $this->database->query('SELECT id,scientific_name,payload FROM entries ORDER BY id');
        if ($statement === false) {
            throw new LogicException('Invalid species stage.');
        }
        while (($row = $statement->fetch(PDO::FETCH_ASSOC)) !== false) {
            yield ['id' => TaxonomyProjection::text($row['id'] ?? null),'scientific_name' => TaxonomyProjection::text($row['scientific_name'] ?? null),'payload' => TaxonomyProjection::text($row['payload'] ?? null)];
        }
    }
    public function __destruct()
    {
        @unlink($this->path);
    }
}
