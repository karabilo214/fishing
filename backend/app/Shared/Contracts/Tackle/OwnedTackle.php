<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Tackle;

interface OwnedTackle
{
    public function snapshot(string $ownerId): TackleInventory;

    public function eligible(string $ownerId, string $id): bool;

    /** Numeric/categorical inventory only: no user prose, filenames or photo bytes.
 * @return list<array<string,mixed>> */
    public function inventory(string $ownerId): array;
}
