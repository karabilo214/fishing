<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Media;

/** Called under the shared media storage lock; implementations read only their module. */
interface MediaReferenceSource
{
    public const string TAG = 'media.reference_sources';

    /** @param list<string> $ids
     * @return list<string> IDs with another live reference belonging to this owner.
     */
    public function referenced(string $owner, array $ids, ?string $excludingType = null, ?string $excludingId = null): array;
}
