<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Application\Sync;

use App\Modules\FishingSessions\Application\Pressure\PressureObservations;
use App\Shared\Contracts\Sync\SyncAction;
use App\Shared\Contracts\Sync\SyncChange;
use App\Shared\Contracts\Sync\SyncEntity;
use App\Shared\Contracts\Sync\SyncOperation;
use App\Shared\Contracts\Sync\SyncResult;
use Illuminate\Database\ConnectionInterface;
use stdClass;

/** Separate opt-in; old devices and guest-data adoption can never grant it implicitly. */
final readonly class PressureConsentSyncEntity implements SyncEntity
{
    public function __construct(private ConnectionInterface $db, private PressureObservations $observations) {}

    public function name(): string
    {
        return 'fishing_pressure_consent';
    }

    public function changes(string $userId, int $afterSeq, int $limit): array
    {
        return $this->db->transaction(function () use ($userId, $afterSeq): array {
            $this->lock($userId);
            $row = $this->ensure($userId);
            return $row->sync_seq > $afterSeq ? [new SyncChange($row->sync_seq, $this->name(), $userId, $row->version, false, ['enabled' => $row->enabled])] : [];
        });
    }

    public function apply(string $userId, SyncOperation $operation): SyncResult
    {
        if ($operation->id !== $userId) {
            return SyncResult::rejected('not_found');
        }
        if ($operation->action === SyncAction::Delete) {
            return SyncResult::rejected('sync_delete_not_allowed');
        }
        if (array_keys($operation->data) !== ['enabled'] || !is_bool($operation->data['enabled'])) {
            return SyncResult::rejected('validation_failed');
        }
        return $this->db->transaction(function () use ($userId, $operation): SyncResult {
            $this->lock($userId);
            $row = $this->ensure($userId);
            $enabled = $operation->data['enabled'];
            // Revocation always wins. A stale device must explicitly grant against the latest version.
            if ($enabled && $operation->baseVersion !== $row->version) {
                return SyncResult::conflict($row->version, ['enabled' => $row->enabled]);
            }
            if ($row->enabled !== $enabled) {
                $this->db->table('fishing_pressure_consents')->where('user_id', $userId)->update(['enabled' => $enabled, 'updated_at' => now()]);
                $this->observations->rebuild($userId);
                $row = $this->ensure($userId);
            }
            return SyncResult::applied($row->version, ['enabled' => $row->enabled]);
        });
    }

    private function lock(string $owner): void
    {
        $this->db->table('users')->where('id', $owner)->lockForUpdate()->firstOrFail();
    }

    /** @return stdClass&object{enabled:bool,version:int,sync_seq:int} */
    private function ensure(string $owner): stdClass
    {
        $this->db->table('fishing_pressure_consents')->insertOrIgnore(['user_id' => $owner, 'enabled' => false, 'created_at' => now(), 'updated_at' => now()]);
        /** @var stdClass&object{enabled:bool,version:int,sync_seq:int} $row */
        $row = $this->db->table('fishing_pressure_consents')->where('user_id', $owner)->firstOrFail();
        return $row;
    }
}
