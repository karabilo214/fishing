<?php

declare(strict_types=1);

namespace App\Modules\Media\Application\Sync;

use App\Modules\Media\Application\MediaStore;
use App\Shared\Contracts\Sync\SyncAction;
use App\Shared\Contracts\Sync\SyncChange;
use App\Shared\Contracts\Sync\SyncEntity;
use App\Shared\Contracts\Sync\SyncOperation;
use App\Shared\Contracts\Sync\SyncResult;
use Illuminate\Database\ConnectionInterface;
use stdClass;

/** Binary uploads are never accepted through JSON sync. Only ready metadata and tombstones sync. */
final readonly class MediaSyncEntity implements SyncEntity
{
    public function __construct(private ConnectionInterface $db, private MediaStore $store) {}

    public function name(): string
    {
        return 'media';
    }

    public function changes(string $userId, int $afterSeq, int $limit): array
    {
        return array_values($this->db->table('media')->where('user_id', $userId)->where('sync_seq', '>', $afterSeq)
            ->where(fn(\Illuminate\Database\Query\Builder $q) => $q->where('state', 'ready')->orWhere('deleted', true))
            ->orderBy('sync_seq')->limit($limit)->get()->map(fn(stdClass $row): SyncChange => $this->change($row))->all());
    }

    public function apply(string $userId, SyncOperation $operation): SyncResult
    {
        $this->store->lockOwned($userId, []);
        /** @var (stdClass&object{version:int,state:string,deleted:bool})|null $row */
        $row = $this->db->table('media')->where('id', $operation->id)->where('user_id', $userId)->lockForUpdate()->first();
        if ($row === null) {
            return SyncResult::rejected('not_found');
        }
        if ($row->state !== 'ready' && ! $row->deleted) {
            return SyncResult::rejected('media_upload_pending');
        }
        if ($operation->baseVersion !== (int) $row->version) {
            return SyncResult::conflict((int) $row->version, $row->deleted ? ['deleted' => true] : $this->store->record($row));
        }
        if ($operation->action !== SyncAction::Delete && ($operation->data['deleted'] ?? null) !== true) {
            return SyncResult::rejected('media_upload_required');
        }
        if (! $row->deleted) {
            $this->db->table('media')->where('id', $operation->id)->update(['deleted' => true, 'updated_at' => now()]);
        }
        // Scheduler performs physical deletion after the sync caller commits.
        /** @var (stdClass&object{version:int})|null $saved */
        $saved = $this->db->table('media')->where('id', $operation->id)->first();
        return SyncResult::applied($saved !== null ? (int) $saved->version : (int) $row->version, ['deleted' => true]);
    }

    private function change(stdClass $row): SyncChange
    {
        /** @var stdClass&object{sync_seq:int,id:string,version:int,deleted:bool} $row */
        return new SyncChange((int) $row->sync_seq, 'media', (string) $row->id, (int) $row->version, (bool) $row->deleted, $row->deleted ? null : $this->store->record($row));
    }
}
