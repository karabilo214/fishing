<?php

declare(strict_types=1);

namespace App\Modules\Species\Infrastructure\Import;

use App\Shared\Contracts\Providers\DataProvider;

/** Local prepared taxonomy import; never invokes a vendor or grants biological approval. */
final readonly class TaxonomyDataset implements DataProvider
{
    public const string ID = 'species-taxonomy-catalogue-v1';
    public function id(): string
    {
        return self::ID;
    }
}
