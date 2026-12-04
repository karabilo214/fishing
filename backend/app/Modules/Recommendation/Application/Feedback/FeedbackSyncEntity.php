<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Application\Feedback;

use App\Shared\Contracts\Sync\SyncAction;
use App\Shared\Contracts\Sync\SyncChange;
use App\Shared\Contracts\Sync\SyncEntity;
use App\Shared\Contracts\Sync\SyncOperation;
use App\Shared\Contracts\Sync\SyncResult;
use Illuminate\Database\ConnectionInterface;
use stdClass;

final readonly class FeedbackSyncEntity implements SyncEntity
{
    public function __construct(private ConnectionInterface $db) {}

    public function name(): string
    {
        return 'recommendation_feedback';
    }

    public function changes(string $userId, int $afterSeq, int $limit): array
    {
        return array_values($this->db->table('recommendation_feedback')->where('user_id', $userId)
            ->where('sync_seq', '>', $afterSeq)->orderBy('sync_seq')->limit($limit)->get()
            ->map(fn(stdClass $row): SyncChange => $this->change($row))->all());
    }

    public function apply(string $userId, SyncOperation $operation): SyncResult
    {
        $row = $this->db->table('recommendation_feedback')->where('id', $operation->id)->where('user_id', $userId)->lockForUpdate()->first();
        if ($row === null) {
            return SyncResult::rejected('not_found');
        }
        $change = $this->change($row);
        if ($operation->action !== SyncAction::Upsert || array_keys($operation->data) !== ['response']
            || ! in_array($operation->data['response'], ['helped', 'not_helped', 'not_tried'], true)) {
            return SyncResult::rejected('validation_failed');
        }
        // A first offline vote may arrive before this device has pulled the target.
        if ($operation->baseVersion !== $change->version && ! ($operation->baseVersion === null && $row->response === null)) {
            return SyncResult::conflict($change->version, $change->data);
        }
        $this->db->table('recommendation_feedback')->where('id', $operation->id)->where('user_id', $userId)
            ->update(['response' => $operation->data['response'], 'updated_at' => now()]);
        $saved = $this->db->table('recommendation_feedback')->where('id', $operation->id)->first();
        if ($saved === null) {
            return SyncResult::rejected('not_found');
        }
        $result = $this->change($saved);
        return SyncResult::applied($result->version, $result->data ?? []);
    }

    private function change(stdClass $row): SyncChange
    {
        /** @var stdClass&object{id:string,sync_seq:int,version:int,response:?string} $row */
        return new SyncChange($row->sync_seq, $this->name(), $row->id, $row->version, false, ['response' => $row->response]);
    }
}
