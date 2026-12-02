<?php

declare(strict_types=1);

namespace App\Modules\Media\Application;

use App\Modules\Media\Domain\CleanPhoto;
use App\Shared\Contracts\Media\PrivateMedia;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Illuminate\Contracts\Config\Repository;
use Illuminate\Contracts\Filesystem\Factory;
use Illuminate\Database\ConnectionInterface;
use SensitiveParameter;
use stdClass;
use Throwable;

final readonly class MediaStore implements PrivateMedia, \App\Shared\Contracts\Media\MediaAttachments
{
    public function __construct(private ConnectionInterface $db, private Factory $files, private Repository $config) {}

    /** @param list<string> $ids
     * @return list<string>
     */
    public function lockOwned(string $owner, array $ids): array
    {
        return $this->db->transaction(function () use ($owner, $ids): array {
            $this->lock();
            $rows = $this->db->table('media')->where('user_id', $owner)->whereIn('id', $ids)->orderBy('id')->lockForUpdate()->get();
            $ready = [];
            foreach ($rows as $row) {
                if (! $row->deleted && $row->state === 'ready' && is_string($row->id)) {
                    $ready[] = $row->id;
                }
            }
            return $ready;
        });
    }

    /** @param list<string> $ids
     * @return list<string>
     */
    public function markDeleted(string $owner, array $ids): array
    {
        return $this->db->transaction(function () use ($owner, $ids): array {
            $this->lockOwned($owner, $ids);
            /** @var list<string> $ready */
            $ready = array_values($this->db->table('media')->where('user_id', $owner)->whereIn('id', $ids)->where(fn(\Illuminate\Database\Query\Builder $q) => $q->where('deleted', true)->orWhere('state', 'ready'))->orderBy('id')->pluck('id')->all());
            foreach ($ready as $id) {
                $this->db->table('media')->where('id', $id)->where('deleted', false)->update(['deleted' => true, 'updated_at' => now()]);
            }
            return $ready;
        });
    }

    public function owns(string $ownerId, string $mediaId): bool
    {
        return $this->db->table('media')->where('id', $mediaId)->where('user_id', $ownerId)->where('state', 'ready')->where('deleted', false)->exists();
    }

    /** @return array{record:array<string,mixed>,created:bool} */
    public function upload(string $owner, string $id, string $purpose, string $processedHash, string $thumbnailHash, #[SensitiveParameter] CleanPhoto $processed, #[SensitiveParameter] CleanPhoto $thumbnail): array
    {
        $created = $this->db->transaction(function () use ($owner, $id, $purpose, $processedHash, $thumbnailHash, $processed, $thumbnail): bool {
            $this->lock();
            // Locking the account also serializes deletion vs reservation.
            if ($this->db->table('users')->where('id', $owner)->lockForUpdate()->first() === null) {
                throw ApiException::of(ErrorCode::NotFound);
            }
            $old = $this->db->table('media')->where('id', $id)->first();
            if ($old !== null) {
                if ($old->user_id !== $owner) {
                    throw ApiException::of(ErrorCode::NotFound);
                }
                if ($old->deleted || $old->state !== 'ready' || $old->purpose !== $purpose || $old->processed_input_sha256 !== $processedHash || $old->thumbnail_input_sha256 !== $thumbnailHash) {
                    throw ApiException::of(ErrorCode::Conflict);
                }
                return false;
            }
            $size = strlen($processed->bytes) + strlen($thumbnail->bytes);
            $ownerUsed = (int) $this->db->table('media')->where('user_id', $owner)->sum('occupied_bytes');
            $globalUsed = (int) $this->db->table('media')->sum('occupied_bytes');
            if ($ownerUsed + $size > $this->config->get('media.owner_bytes') || $globalUsed + $size > $this->config->get('media.global_bytes')) {
                throw ApiException::of(ErrorCode::MediaStorageQuotaExceeded);
            }
            $this->db->table('media')->insert(['id' => $id, 'user_id' => $owner, 'purpose' => $purpose, 'processed_input_sha256' => $processedHash, 'thumbnail_input_sha256' => $thumbnailHash, 'state' => 'pending', 'occupied_bytes' => $size, 'created_at' => now(), 'updated_at' => now()]);
            foreach (['processed' => $processed, 'thumbnail' => $thumbnail] as $variant => $photo) {
                $this->db->table('media_variants')->insert(['media_id' => $id, 'variant' => $variant, 'mime_type' => $photo->mime, 'bytes' => strlen($photo->bytes), 'width' => $photo->width, 'height' => $photo->height, 'sha256' => hash('sha256', $photo->bytes)]);
            }
            return true;
        });
        if ($created) {
            try {
                $this->db->transaction(function () use ($owner, $id, $processed, $thumbnail): void {
                    $this->lock();
                    $row = $this->owned($owner, $id);
                    if ($row->state !== 'pending' || $row->deleted) {
                        throw ApiException::of(ErrorCode::Conflict);
                    }
                    // Final writes and recovery share the same lock. A crash retains the reservation.
                    $disk = $this->disk();
                    if (! $disk->put($this->path($id, 'processed'), $processed->bytes) || ! $disk->put($this->path($id, 'thumbnail'), $thumbnail->bytes)) {
                        throw ApiException::of(ErrorCode::ServiceUnavailable);
                    }
                    $this->db->table('media')->where('id', $id)->update(['state' => 'ready', 'updated_at' => now()]);
                });
            } catch (Throwable) {
                // A persisted pending reservation is deliberately not refunded until disk cleanup succeeds.
                throw ApiException::of(ErrorCode::ServiceUnavailable);
            }
        }
        return ['record' => $this->get($owner, $id), 'created' => $created];
    }

    /** @return array<string,mixed> */
    public function get(string $owner, string $id): array
    {
        $row = $this->owned($owner, $id);
        if ($row->state !== 'ready') {
            throw ApiException::of(ErrorCode::Conflict);
        }
        return $this->record($row);
    }

    /** @return list<array<string,mixed>> */
    public function listing(string $owner, ?string $after): array
    {
        $query = $this->db->table('media')->where('user_id', $owner)->where('state', 'ready')->where('deleted', false)->orderBy('id')->limit(50);
        if ($after !== null) {
            $query->where('id', '>', $after);
        }
        return array_values($query->get()->map(fn(stdClass $row): array => $this->record($row))->all());
    }

    /** @return array{bytes:string,mime:string} */
    public function download(string $owner, string $id, string $variant): array
    {
        return $this->db->transaction(function () use ($owner, $id, $variant): array {
            $this->lock();
            $row = $this->owned($owner, $id);
            /** @var (stdClass&object{mime_type:string,sha256:string})|null $meta */
            $meta = $this->db->table('media_variants')->where('media_id', $id)->where('variant', $variant)->first();
            if ($row->state !== 'ready' || $meta === null) {
                throw ApiException::of(ErrorCode::NotFound);
            }
            try {
                $bytes = $this->disk()->get($this->path($id, $variant));
                if ($bytes === null || hash('sha256', $bytes) !== $meta->sha256) {
                    throw ApiException::of(ErrorCode::ServiceUnavailable);
                }
                return ['bytes' => $bytes, 'mime' => (string) $meta->mime_type];
            } catch (Throwable) {
                throw ApiException::of(ErrorCode::ServiceUnavailable);
            }
        });
    }

    public function delete(string $owner, string $id, string $version): void
    {
        $this->db->transaction(function () use ($owner, $id, $version): void {
            $this->lock();
            /** @var (stdClass&object{version:int,deleted:bool})|null $row */
            $row = $this->db->table('media')->where('id', $id)->where('user_id', $owner)->first();
            if ($row === null) {
                throw ApiException::of(ErrorCode::NotFound);
            }
            if ((string) $row->version !== $version) {
                throw ApiException::of(ErrorCode::Conflict);
            }
            if (! $row->deleted) {
                $this->db->table('media')->where('id', $id)->update(['deleted' => true, 'updated_at' => now()]);
            }
        });
        $this->cleanup($id);
    }

    /** Explicit recovery: pending is aborted, never retried or silently refunded. */
    public function cleanup(?string $id = null, bool $includePending = false): bool
    {
        $ids = $this->db->table('media')->where('occupied_bytes', '>', 0)->where(function (\Illuminate\Database\Query\Builder $q) use ($includePending): void {
            $q->where('deleted', true)->orWhereNull('user_id');
            if ($includePending) {
                $q->orWhere('state', 'pending');
            }
        })->when($id !== null, fn($q) => $q->where('id', $id))->pluck('id');
        $success = true;
        foreach ($ids as $candidate) {
            if (! is_string($candidate)) {
                throw ApiException::of(ErrorCode::ServiceUnavailable);
            }
            try {
                $this->db->transaction(function () use ($candidate): void {
                    $this->lock();
                    $row = $this->db->table('media')->where('id', $candidate)->first();
                    if ($row === null || (! $row->deleted && $row->user_id !== null && $row->state !== 'pending')) {
                        return;
                    }
                    $disk = $this->disk();
                    foreach (['processed', 'thumbnail'] as $variant) {
                        $path = $this->path((string) $candidate, $variant);
                        if ($disk->exists($path) && ! $disk->delete($path)) {
                            throw ApiException::of(ErrorCode::ServiceUnavailable);
                        }
                    }
                    $this->db->table('media_variants')->where('media_id', $candidate)->delete();
                    $this->db->table('media')->where('id', $candidate)->update(['state' => 'removed', 'deleted' => true, 'occupied_bytes' => 0, 'processed_input_sha256' => str_repeat('0', 64), 'thumbnail_input_sha256' => str_repeat('0', 64), 'updated_at' => now()]);
                });
            } catch (Throwable) {
                // Keep the durable manifest and occupied quota for a later explicit recovery pass.
                $success = false;
            }
        }
        return $success;
    }

    private function owned(string $owner, string $id): stdClass
    {
        return $this->db->table('media')->where('id', $id)->where('user_id', $owner)->where('deleted', false)->first() ?? throw ApiException::of(ErrorCode::NotFound);
    }

    private function lock(): void
    {
        if ($this->db->table('media_storage_control')->where('id', 1)->lockForUpdate()->first() === null) {
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }
    }

    private function disk(): \Illuminate\Contracts\Filesystem\Filesystem
    {
        // Disable Flysystem exception reporting: upstream exceptions may contain private paths.
        return $this->files->disk('media-private');
    }

    private function path(string $id, string $variant): string
    {
        return strtolower($id) . '/' . $variant;
    }

    /** @return array<string,mixed> */
    public function record(stdClass $row): array
    {
        /** @var stdClass&object{id:string,purpose:string,version:int,processed_input_sha256:string,thumbnail_input_sha256:string,created_at:string,updated_at:string} $row */
        $variants = $this->db->table('media_variants')->where('media_id', $row->id)->orderBy('variant')->get()->map(static function (stdClass $v): array {
            /** @var stdClass&object{variant:string,mime_type:string,bytes:int,width:int,height:int,sha256:string} $v */
            return ['variant' => $v->variant, 'mime_type' => $v->mime_type, 'bytes' => (string) $v->bytes, 'width' => $v->width, 'height' => $v->height, 'sha256' => $v->sha256];
        })->all();
        return ['id' => $row->id, 'purpose' => $row->purpose, 'visibility' => 'private', 'version' => (string) $row->version, 'upload_manifest' => ['purpose' => $row->purpose, 'processed_sha256' => $row->processed_input_sha256, 'thumbnail_sha256' => $row->thumbnail_input_sha256], 'created_at' => \Carbon\CarbonImmutable::parse($row->created_at)->utc()->format('Y-m-d\TH:i:s.u\Z'), 'updated_at' => \Carbon\CarbonImmutable::parse($row->updated_at)->utc()->format('Y-m-d\TH:i:s.u\Z'), 'variants' => $variants];
    }
}
