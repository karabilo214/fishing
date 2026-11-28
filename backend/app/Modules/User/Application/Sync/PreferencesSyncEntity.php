<?php

declare(strict_types=1);

namespace App\Modules\User\Application\Sync;

use App\Modules\User\Application\ProfileRules;
use App\Modules\User\Application\ProfileService;
use App\Modules\User\Domain\Models\Preferences;
use App\Shared\Contracts\Sync\SyncAction;
use App\Shared\Contracts\Sync\SyncChange;
use App\Shared\Contracts\Sync\SyncEntity;
use App\Shared\Contracts\Sync\SyncOperation;
use App\Shared\Contracts\Sync\SyncResult;
use Illuminate\Contracts\Validation\Factory as Validator;

/**
 * Display units as a synchronisable record (id = user id). Same optimistic conflict policy as the profile.
 */
final readonly class PreferencesSyncEntity implements SyncEntity
{
    public function __construct(
        private ProfileService $profiles,
        private Validator $validator,
    ) {}

    public function name(): string
    {
        return 'preferences';
    }

    public function changes(string $userId, int $afterSeq, int $limit): array
    {
        $this->profiles->ensure($userId);

        return array_values(Preferences::query()
            ->where('user_id', $userId)
            ->where('sync_seq', '>', $afterSeq)
            ->orderBy('sync_seq')
            ->limit($limit)
            ->get()
            ->map(fn(Preferences $p): SyncChange => new SyncChange($p->sync_seq, $this->name(), $p->user_id, $p->version, false, $this->data($p)))
            ->values()
            ->all());
    }

    public function apply(string $userId, SyncOperation $operation): SyncResult
    {
        if ($operation->id !== $userId) {
            return SyncResult::rejected('not_found');
        }

        if ($operation->action === SyncAction::Delete) {
            return SyncResult::rejected('sync_delete_not_allowed');
        }

        $this->profiles->ensure($userId);
        $preferences = Preferences::query()->whereKey($userId)->lockForUpdate()->firstOrFail();

        if ($operation->baseVersion !== $preferences->version) {
            return SyncResult::conflict($preferences->version, $this->data($preferences));
        }

        $units = is_array($operation->data['units'] ?? null) ? $operation->data['units'] : [];
        $validator = $this->validator->make(['units' => $units], ProfileRules::units('units.'));

        if ($validator->fails()) {
            /** @var array<string, list<string>> $errors */
            $errors = $validator->errors()->toArray();

            return SyncResult::rejected('validation_failed', $errors);
        }

        /** @var array<string, string> $validUnits */
        $validUnits = $validator->validated()['units'] ?? [];
        $changes = [];
        foreach ($validUnits as $key => $value) {
            $changes["{$key}_unit"] = $value;
        }

        $preferences->fill($changes)->save();
        $preferences->refresh();

        return SyncResult::applied($preferences->version, $this->data($preferences));
    }

    /**
     * @return array<string, mixed>
     */
    private function data(Preferences $p): array
    {
        return ['units' => [
            'length' => $p->length_unit->value,
            'distance' => $p->distance_unit->value,
            'weight' => $p->weight_unit->value,
            'temperature' => $p->temperature_unit->value,
            'speed' => $p->speed_unit->value,
            'pressure' => $p->pressure_unit->value,
        ]];
    }
}
