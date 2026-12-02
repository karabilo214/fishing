<?php

declare(strict_types=1);

namespace App\Modules\Tackle\Application\Sync;

use App\Modules\Tackle\Application\TackleStore;
use App\Shared\Contracts\Media\MediaAttachments;
use App\Shared\Contracts\Sync\SyncAction;
use App\Shared\Contracts\Sync\SyncChange;
use App\Shared\Contracts\Sync\SyncEntity;
use App\Shared\Contracts\Sync\SyncOperation;
use App\Shared\Contracts\Sync\SyncResult;
use App\Shared\Exceptions\ApiException;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Validation\ValidationException;
use stdClass;

final readonly class TackleSyncEntity implements SyncEntity
{
    public function __construct(private ConnectionInterface $db, private TackleStore $store, private MediaAttachments $media) {}
    public function name(): string
    {
        return 'tackle';
    }

    public function changes(string $userId, int $afterSeq, int $limit): array
    {
        return $this->db->transaction(function () use ($userId, $afterSeq, $limit): array {
            $this->media->lockOwned($userId, []);
            return array_values($this->db->table('user_tackle')->where('user_id', $userId)->where('sync_seq', '>', $afterSeq)->orderBy('sync_seq')->limit($limit)->lockForUpdate()->get()->map(function (stdClass $row): SyncChange {
                /** @var stdClass&object{id:string,version:int,sync_seq:int,deleted:bool} $row */
                return new SyncChange($row->sync_seq, 'tackle', $row->id, $row->version, $row->deleted, $row->deleted ? null : $this->store->record($row));
            })->all());
        });
    }

    public function apply(string $userId, SyncOperation $operation): SyncResult
    {
        $this->media->lockOwned($userId, []);
        /** @var (stdClass&object{id:string,user_id:string,version:int,deleted:bool,delete_outcome:?string})|null $row */
        $row = $this->db->table('user_tackle')->where('id', $operation->id)->lockForUpdate()->first();
        if ($row !== null && $row->user_id !== $userId) {
            return SyncResult::rejected('not_found');
        }
        $deleted = $operation->action === SyncAction::Delete || ($operation->data['deleted'] ?? null) === true;
        $expected = $operation->baseVersion ?? 0;
        if (($row->version ?? 0) !== $expected) {
            if ($row === null) {
                return SyncResult::rejected('not_found');
            }
            return SyncResult::conflict($row->version, $row->deleted ? $this->outcome($row) : $this->store->record($row));
        }
        try {
            if ($deleted) {
                $input = validator($operation->data, ['delete_photos' => ['sometimes', 'boolean'], 'delete_photo_ids' => ['sometimes', 'array', 'list'], 'delete_photo_ids.*' => ['required', 'uuid', 'distinct:ignore_case']])->validate();
                /** @var array{delete_photos?:bool|int|string,delete_photo_ids?:list<string>} $input */
                $result = $this->store->delete($userId, $operation->id, $expected, (bool) ($input['delete_photos'] ?? false), isset($input['delete_photo_ids']) ? array_map(strtolower(...), $input['delete_photo_ids']) : null);
                return SyncResult::applied($result['version'], $result);
            }
            if ($row?->deleted) {
                return SyncResult::rejected('tackle_deleted');
            }
            $input = $operation->data;
            if (isset($input['id']) && $input['id'] !== $operation->id) {
                return SyncResult::rejected('validation_failed');
            }
            unset($input['id'], $input['version'], $input['created_at'], $input['updated_at']);
            $result = $row === null ? $this->store->create($userId, $operation->id, $input)['record'] : $this->store->update($userId, $operation->id, $expected, $input);
            /** @var int $version */
            $version = $result['version'];
            return SyncResult::applied($version, $result);
        } catch (ValidationException $e) {
            /** @var array<string,list<string>> $errors */
            $errors = $e->errors();
            return SyncResult::rejected('validation_failed', $errors);
        } catch (ApiException $e) {
            if ($e->status >= 500) {
                throw $e;
            }
            return SyncResult::rejected($e->errorCode);
        } catch (\Illuminate\Database\QueryException) {
            throw ApiException::of(\App\Shared\Exceptions\ErrorCode::ServiceUnavailable);
        }
    }

    /** @return array<string,mixed> */
    private function outcome(stdClass $row): array
    {
        /** @var stdClass&object{delete_outcome:?string} $row */
        /** @var array<string,mixed> $outcome */
        $outcome = json_decode($row->delete_outcome ?? '{"deleted":true}', true, flags: JSON_THROW_ON_ERROR);
        return ['deleted' => true, 'deleted_photo_ids' => [], 'retained_photo_ids' => [], 'pending_photo_ids' => [], ...$outcome];
    }
}
