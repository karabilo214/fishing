<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Domain;

use Ramsey\Uuid\Uuid;

/** Deterministic waterbody identity: re-importing a source never renames a waterbody. */
final class WaterbodyId
{
    private const string NAMESPACE = '0b4f3c7e-5d2a-4f43-9a1e-6c2d8f1b7a30';

    public static function for(string $source, string $sourceId): string
    {
        return Uuid::uuid5(self::NAMESPACE, $source . "\x1f" . $sourceId)->toString();
    }
}
