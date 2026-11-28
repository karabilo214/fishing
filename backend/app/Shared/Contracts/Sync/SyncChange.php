<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Sync;

/**
 * A server-side change delivered by pull. Deleted records are tombstones (data = null).
 */
final readonly class SyncChange
{
    /**
     * @param  array<string, mixed>|null  $data
     */
    public function __construct(
        public int $seq,
        public string $entity,
        public string $id,
        public int $version,
        public bool $deleted,
        public ?array $data,
    ) {}

    /**
     * @return array<string, mixed>
     */
    public function toArray(): array
    {
        return [
            'entity' => $this->entity,
            'id' => $this->id,
            'version' => $this->version,
            'deleted' => $this->deleted,
            'data' => $this->data,
        ];
    }
}
