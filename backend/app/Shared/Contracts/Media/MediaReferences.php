<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Media;

interface MediaReferences
{
    /** Call inside a transaction after MediaAttachments::lockOwned().
     * @param list<string> $ids
     * @return list<string>
     */
    public function referenced(string $owner, array $ids, ?string $excludingType = null, ?string $excludingId = null): array;
}
