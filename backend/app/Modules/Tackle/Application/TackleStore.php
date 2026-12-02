<?php

declare(strict_types=1);

namespace App\Modules\Tackle\Application;

use App\Shared\Contracts\Media\MediaAttachments;
use App\Shared\Contracts\Tackle\OwnedTackle;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Carbon\CarbonImmutable;
use Closure;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Validation\ValidationException;
use SensitiveParameter;
use stdClass;

final readonly class TackleStore implements OwnedTackle
{
    public function __construct(private ConnectionInterface $db, private TackleRules $rules, private MediaAttachments $media) {}

    /**
 * @param array<string,mixed> $input
 * @return array{record:array<string,mixed>,created:bool} */
    public function create(string $owner, string $id, #[SensitiveParameter] array $input): array
    {
        $input = $this->rules->validate($input);
        return $this->transaction(function () use ($owner, $id, $input): array {
            $this->media->lockOwned($owner, []);
            $this->ownerLock($owner);
            $row = $this->db->table('user_tackle')->where('id', $id)->lockForUpdate()->first();
            $hash = self::fingerprint($input);
            if ($row !== null) {
                if ($row->user_id !== $owner) {
                    throw ApiException::of(ErrorCode::NotFound);
                }
                if ($row->deleted || $row->create_sha256 !== $hash) {
                    throw ApiException::of(ErrorCode::Conflict);
                }
                return ['record' => $this->record($row), 'created' => false];
            }
            $this->checkPhotos($owner, $input);
            $this->db->table('user_tackle')->insert(['id' => $id, 'user_id' => $owner, 'create_sha256' => $hash, 'category' => $input['category'], 'name' => $input['name'], 'quantity' => $input['quantity'], 'available' => $input['available'], 'archived' => $input['archived'], 'created_at' => now(), 'updated_at' => now()]);
            $this->attributes($id, $input);
            return ['record' => $this->get($owner, $id), 'created' => true];
        });
    }

    /**
 * @param array<string,mixed> $patch
 * @return array<string,mixed> */
    public function update(string $owner, string $id, int $baseVersion, #[SensitiveParameter] array $patch): array
    {
        $patch = $this->rules->validate($patch, true);
        return $this->transaction(function () use ($owner, $id, $baseVersion, $patch): array {
            $this->media->lockOwned($owner, []);
            $this->ownerLock($owner);
            $row = $this->owned($owner, $id, true);
            if ($row->version !== $baseVersion) {
                throw ApiException::of(ErrorCode::Conflict);
            }
            $input = $this->rules->validate(array_replace($this->input($row), $patch));
            $this->checkPhotos($owner, $input);
            $this->attributes($id, $input);
            $this->db->table('user_tackle')->where('id', $id)->update(['category' => $input['category'], 'name' => $input['name'], 'quantity' => $input['quantity'], 'available' => $input['available'], 'archived' => $input['archived'], 'updated_at' => now()]);
            return $this->get($owner, $id);
        });
    }

    /**
 * @param list<string>|null $candidates
 * @return array{deleted:true,version:int,deleted_photo_ids:list<string>,retained_photo_ids:list<string>,pending_photo_ids:list<string>} */
    public function delete(string $owner, string $id, int $version, bool $deletePhotos, ?array $candidates = null): array
    {
        return $this->transaction(function () use ($owner, $id, $version, $deletePhotos, $candidates): array {
            $this->media->lockOwned($owner, []);
            $this->ownerLock($owner);
            /** @var (stdClass&object{user_id:string,version:int,deleted:bool,delete_outcome:?string})|null $row */
            $row = $this->db->table('user_tackle')->where('id', $id)->lockForUpdate()->first();
            if ($row !== null && $row->user_id !== $owner) {
                throw ApiException::of(ErrorCode::NotFound);
            }
            if (($row->version ?? 0) !== $version) {
                throw ApiException::of(ErrorCode::Conflict);
            }
            if ($row?->deleted) {
                /** @var array{deleted_photo_ids?:list<string>,retained_photo_ids?:list<string>,pending_photo_ids?:list<string>} $previous */
                $previous = json_decode($row->delete_outcome ?? '{}', true, flags: JSON_THROW_ON_ERROR);
                $retryIds = $candidates ?? array_values(array_unique([...($previous['deleted_photo_ids'] ?? []), ...($previous['retained_photo_ids'] ?? []), ...($previous['pending_photo_ids'] ?? [])]));
                // The gear is already a tombstone. Refresh only the cross-module outcome, not its version.
                return ['deleted' => true, 'version' => $row->version, ...$this->classifyPhotoDeletion($owner, $id, $deletePhotos ? $retryIds : [])];
            }
            if ($row === null) {
                // A deletion that won the race prevents a late create with this UUID.
                $selected = $deletePhotos ? ($candidates ?? []) : [];
                $outcome = ['deleted' => true, ...$this->classifyPhotoDeletion($owner, $id, $selected)];
                $this->db->table('user_tackle')->insert(['id' => $id, 'user_id' => $owner, 'category' => 'other', 'name' => '', 'quantity' => 0, 'available' => false, 'archived' => false, 'deleted' => true, 'create_sha256' => str_repeat('0', 64), 'delete_outcome' => json_encode($outcome, JSON_THROW_ON_ERROR), 'created_at' => now(), 'updated_at' => now()]);
            } else {
                /** @var list<string> $attached */
                $attached = $this->input($row)['photo_ids'];
                if ($candidates !== null && array_diff($candidates, $attached) !== []) {
                    throw ValidationException::withMessages(['delete_photo_ids' => ['Deletion candidates must be attached to this tackle.']]);
                }
                $selected = $deletePhotos ? array_values(array_intersect($attached, $candidates ?? $attached)) : [];
                $outcome = ['deleted' => true, ...$this->classifyPhotoDeletion($owner, $id, $selected)];
                $this->db->table('user_tackle')->where('id', $id)->update(['deleted' => true, 'delete_outcome' => json_encode($outcome, JSON_THROW_ON_ERROR), 'updated_at' => now()]);
            }
            $saved = $this->db->table('user_tackle')->where('id', $id)->value('version');
            return [...$outcome, 'version' => is_int($saved) ? $saved : 1];
        });
    }

    /** @return array<string,mixed> */
    public function get(string $owner, string $id): array
    {
        return $this->transaction(function () use ($owner, $id): array {
            $this->media->lockOwned($owner, []);
            return $this->record($this->owned($owner, $id, true));
        });
    }

    /** @return list<array<string,mixed>> */
    public function listing(string $owner, ?string $after, bool $includeArchived): array
    {
        return $this->transaction(function () use ($owner, $after, $includeArchived): array {
            $this->media->lockOwned($owner, []);
            $query = $this->db->table('user_tackle')->where('user_id', $owner)->where('deleted', false)->orderBy('id')->limit(50)->lockForUpdate();
            if (! $includeArchived) {
                $query->where('archived', false);
            }
            if ($after !== null) {
                $query->where('id', '>', $after);
            }
            return array_values($query->get()->map(fn(stdClass $row): array => $this->record($row))->all());
        });
    }

    public function snapshot(string $ownerId): \App\Shared\Contracts\Tackle\TackleInventory
    {
        return new \App\Shared\Contracts\Tackle\TackleInventory($this->inventory($ownerId));
    }

    public function eligible(string $ownerId, string $id): bool
    {
        return $this->db->table('user_tackle')->where('id', $id)->where('user_id', $ownerId)->where('deleted', false)->where('archived', false)->where('available', true)->where('quantity', '>', 0)->exists();
    }

    public function inventory(string $ownerId): array
    {
        return $this->transaction(function () use ($ownerId): array {
            $this->media->lockOwned($ownerId, []);
            return array_values($this->db->table('user_tackle')->where('user_id', $ownerId)->where('deleted', false)->where('archived', false)->where('available', true)->where('quantity', '>', 0)->orderBy('id')->lockForUpdate()->get()->map(function (stdClass $row): array {
                $record = $this->record($row);
                return array_intersect_key($record, array_flip(['id', 'category', 'quantity', 'length_m', 'weight_kg']));
            })->all());
        });
    }

    /**
     * @param list<string> $selected
     * @return array{deleted_photo_ids:list<string>,retained_photo_ids:list<string>,pending_photo_ids:list<string>}
     */
    private function classifyPhotoDeletion(string $owner, string $id, array $selected): array
    {
        $this->media->lockOwned($owner, $selected);
        $safe = [];
        $shared = [];
        foreach ($selected as $photo) {
            // Only the caller's own links may prove sharing; foreign and unknown UUIDs look identical.
            $referenced = $this->db->table('tackle_photos')->join('user_tackle', 'user_tackle.id', '=', 'tackle_photos.tackle_id')
                ->where('user_tackle.user_id', $owner)->where('media_id', $photo)->where('tackle_id', '!=', $id)->where('user_tackle.deleted', false)->exists();
            if ($referenced) {
                $shared[] = $photo;
            } else {
                $safe[] = $photo;
            }
        }
        $deleted = $this->media->markDeleted($owner, $safe);
        return ['deleted_photo_ids' => $deleted, 'retained_photo_ids' => $shared, 'pending_photo_ids' => array_values(array_diff($selected, $deleted, $shared))];
    }

    /**
     * @template T
     * @param Closure():T $work
     * @return T
     */
    private function transaction(Closure $work): mixed
    {
        try {
            return $this->db->transaction($work);
        } catch (\Illuminate\Database\QueryException) {
            // SQL bindings can contain private names and notes. Never retain the driver cause.
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }
    }

    private function ownerLock(string $owner): void
    {
        if ($this->db->table('users')->where('id', $owner)->lockForUpdate()->first() === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }
    }

    /** @return stdClass&object{id:string,user_id:string,version:int,category:string,name:string,quantity:int,available:bool,archived:bool,deleted:bool,created_at:string,updated_at:string} */
    private function owned(string $owner, string $id, bool $lock = false): stdClass
    {
        $query = $this->db->table('user_tackle')->where('id', $id)->where('user_id', $owner)->where('deleted', false);
        if ($lock) {
            $query->lockForUpdate();
        }
        /** @var (stdClass&object{id:string,user_id:string,version:int,category:string,name:string,quantity:int,available:bool,archived:bool,deleted:bool,created_at:string,updated_at:string})|null $row */
        $row = $query->first();
        return $row ?? throw ApiException::of(ErrorCode::NotFound);
    }

    /** @return array<string,mixed> */
    public function record(stdClass $row): array
    {
        /** @var stdClass&object{id:string,version:int,created_at:string,updated_at:string} $row */
        return ['id' => $row->id, 'version' => $row->version, ...$this->input($row), 'created_at' => CarbonImmutable::parse($row->created_at)->utc()->format('Y-m-d\TH:i:s.u\Z'), 'updated_at' => CarbonImmutable::parse($row->updated_at)->utc()->format('Y-m-d\TH:i:s.u\Z')];
    }

    /** @return array<string,mixed> */
    public function input(stdClass $row): array
    {
        /** @var stdClass&object{id:string,category:string,name:string,quantity:int,available:bool,archived:bool} $row */
        $input = array_replace(array_fill_keys(TackleRules::OPTIONAL, null), ['category' => $row->category, 'name' => $row->name, 'quantity' => $row->quantity, 'available' => $row->available, 'archived' => $row->archived]);
        foreach ($this->db->table('user_tackle_attributes')->where('tackle_id', $row->id)->get() as $attribute) {
            /** @var stdClass&object{key:string,value:string} $attribute */
            $input[$attribute->key] = json_decode($attribute->value, true, flags: JSON_THROW_ON_ERROR);
        }
        $input['photo_ids'] = $this->db->table('tackle_photos')->where('tackle_id', $row->id)->orderBy('position')->pluck('media_id')->all();
        return $input;
    }

    /** @param array<string,mixed> $input */
    private function attributes(string $id, array $input): void
    {
        $this->db->table('user_tackle_attributes')->where('tackle_id', $id)->delete();
        foreach (TackleRules::OPTIONAL as $key) {
            if ($input[$key] !== null) {
                $this->db->table('user_tackle_attributes')->insert(['tackle_id' => $id, 'key' => $key, 'value' => json_encode($input[$key], JSON_THROW_ON_ERROR)]);
            }
        }
        $this->db->table('tackle_photos')->where('tackle_id', $id)->delete();
        /** @var list<string> $photos */
        $photos = $input['photo_ids'];
        foreach ($photos as $position => $photo) {
            $this->db->table('tackle_photos')->insert(['tackle_id' => $id, 'media_id' => $photo, 'position' => $position]);
        }
    }

    /** @param array<string,mixed> $input */
    private function checkPhotos(string $owner, array $input): void
    {
        /** @var list<string> $photos */
        $photos = $input['photo_ids'];
        if (array_diff($photos, $this->media->lockOwned($owner, $photos)) !== []) {
            throw ValidationException::withMessages(['photo_ids' => ['A ready private photo owned by this account is required.']]);
        }
    }

    /** @param array<string,mixed> $input */
    public static function fingerprint(array $input): string
    {
        ksort($input);
        return hash('sha256', json_encode($input, JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION));
    }
}
