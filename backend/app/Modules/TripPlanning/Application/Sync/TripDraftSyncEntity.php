<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Application\Sync;

use App\Modules\TripPlanning\Application\TripDraftRules;
use App\Shared\Contracts\Sync\SyncAction;
use App\Shared\Contracts\Sync\SyncChange;
use App\Shared\Contracts\Sync\SyncEntity;
use App\Shared\Contracts\Sync\SyncOperation;
use App\Shared\Contracts\Sync\SyncResult;
use Illuminate\Contracts\Validation\Factory;
use Illuminate\Database\ConnectionInterface;
use stdClass;

final readonly class TripDraftSyncEntity implements SyncEntity
{
    public function __construct(private ConnectionInterface $db, private Factory $validator) {}

    public function name(): string
    {
        return 'trip_draft';
    }

    public function changes(string $userId, int $afterSeq, int $limit): array
    {
        $rows = $this->db->table('trip_drafts')->where('user_id', $userId)->where('sync_seq', '>', $afterSeq)->orderBy('sync_seq')->limit($limit)->get();
        return array_values($rows->map(fn(stdClass $row): SyncChange => $this->change($row))->all());
    }

    public function apply(string $userId, SyncOperation $operation): SyncResult
    {
        // A shared UUID must never expose or overwrite another owner's draft.
        $row = $this->db->table('trip_drafts')->where('id', $operation->id)->lockForUpdate()->first();
        if ($row !== null && $row->user_id !== $userId) {
            return SyncResult::rejected('not_found');
        }
        if ($row !== null && $operation->baseVersion !== $this->change($row)->version) {
            $change = $this->change($row);
            return SyncResult::conflict($change->version, $change->data ?? ['deleted' => true]);
        }
        if ($row === null && $operation->baseVersion !== null) {
            return SyncResult::rejected('not_found');
        }
        $deleted = $operation->action === SyncAction::Delete || ($operation->data['deleted'] ?? null) === true;
        $input = is_array($operation->data['draft'] ?? null) ? $operation->data['draft'] : [];
        if (! $deleted && ! is_array($operation->data['draft'] ?? null)) {
            return SyncResult::rejected('validation_failed');
        }
        if (! $deleted) {
            /** @var array<string,mixed> $stored */
            $stored = $row !== null && is_string($row->input) ? json_decode($row->input, true, flags: JSON_THROW_ON_ERROR) : [];
            $input = array_replace($stored, $input);
            $validator = $this->validator->make($input, TripDraftRules::rules());
            if ($validator->fails()) {
                /** @var array<string,list<string>> $errors */
                $errors = $validator->errors()->toArray();
                return SyncResult::rejected('validation_failed', $errors);
            }
            /** @var array<string,mixed> $valid */
            $valid = $validator->validated();
            $input = TripDraftRules::normalise($valid);
        }
        $values = ['input' => json_encode((object) $input, JSON_THROW_ON_ERROR), 'deleted' => $deleted, 'updated_at' => now()];
        if ($row === null) {
            $this->db->table('trip_drafts')->insert($values + ['id' => $operation->id, 'user_id' => $userId, 'created_at' => now()]);
        } else {
            $this->db->table('trip_drafts')->where('id', $operation->id)->where('user_id', $userId)->update($values);
        }
        $saved = $this->db->table('trip_drafts')->where('id', $operation->id)->first();
        if ($saved === null) {
            return SyncResult::rejected('not_found');
        }
        $change = $this->change($saved);
        return SyncResult::applied($change->version, $change->data ?? ['deleted' => true]);
    }

    private function change(stdClass $row): SyncChange
    {
        /** @var stdClass&object{sync_seq:int,id:string,version:int,deleted:bool,input:string,created_at:string,updated_at:string} $row */
        /** @var array<string,mixed> $input */
        $input = json_decode($row->input, true, flags: JSON_THROW_ON_ERROR);
        return new SyncChange($row->sync_seq, $this->name(), $row->id, $row->version, $row->deleted, $row->deleted ? null : ['draft' => $input === [] ? (object) [] : $input, 'created_at' => \Carbon\CarbonImmutable::parse($row->created_at)->utc()->format('Y-m-d\TH:i:s.u\Z'), 'updated_at' => \Carbon\CarbonImmutable::parse($row->updated_at)->utc()->format('Y-m-d\TH:i:s.u\Z')]);
    }
}
