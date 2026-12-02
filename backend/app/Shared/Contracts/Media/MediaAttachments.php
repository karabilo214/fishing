<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Media;

/** Call inside the owning module's transaction before taking owner or attachment locks. */
interface MediaAttachments
{
    /** Locks the storage control and sorted private rows until the caller commits.
 * @param list<string> $ids
 * @return list<string> */
    public function lockOwned(string $owner, array $ids): array;

    /** Logical removal only; physical cleanup and quota release happen after commit.
 * @param list<string> $ids
 * @return list<string> */
    public function markDeleted(string $owner, array $ids): array;
}
