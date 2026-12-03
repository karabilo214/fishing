<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Sync;

use SensitiveParameter;

/**
 * One change pushed by a device (spec §24).
 *
 * opId is generated once on the device and stored in its queue: re-sending it is safe.
 * baseVersion is the version the device edited (null for a record created on the device).
 */
final readonly class SyncOperation
{
    /**
     * @param  array<string, mixed>  $data
     */
    public function __construct(
        public string $opId,
        public string $entity,
        public string $id,
        public SyncAction $action,
        public ?int $baseVersion,
        #[SensitiveParameter]
        public array $data,
        #[SensitiveParameter]
        public ?string $dataJson = null,
    ) {}
}
