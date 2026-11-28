<?php

declare(strict_types=1);

namespace App\Modules\User\Application\Sync;

use App\Modules\User\Application\ProfileRules;
use App\Modules\User\Application\ProfileService;
use App\Modules\User\Domain\Enums\FishingMethod;
use App\Modules\User\Domain\Models\Profile;
use App\Shared\Contracts\Sync\SyncAction;
use App\Shared\Contracts\Sync\SyncChange;
use App\Shared\Contracts\Sync\SyncEntity;
use App\Shared\Contracts\Sync\SyncOperation;
use App\Shared\Contracts\Sync\SyncResult;
use Illuminate\Contracts\Validation\Factory as Validator;

/**
 * The user's profile as a synchronisable record (id = user id, one per user, cannot be deleted).
 * Conflict policy: optimistic — a change based on an outdated version is returned as a conflict
 * with the server state, and the device merges it explicitly.
 */
final readonly class ProfileSyncEntity implements SyncEntity
{
    public function __construct(
        private ProfileService $profiles,
        private Validator $validator,
    ) {}

    public function name(): string
    {
        return 'profile';
    }

    public function changes(string $userId, int $afterSeq, int $limit): array
    {
        $this->profiles->ensure($userId);

        return array_values(Profile::query()
            ->where('user_id', $userId)
            ->where('sync_seq', '>', $afterSeq)
            ->orderBy('sync_seq')
            ->limit($limit)
            ->get()
            ->map(fn(Profile $p): SyncChange => new SyncChange($p->sync_seq, $this->name(), $p->user_id, $p->version, false, $this->data($p)))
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
        $profile = Profile::query()->whereKey($userId)->lockForUpdate()->firstOrFail();

        if ($operation->baseVersion !== $profile->version) {
            return SyncResult::conflict($profile->version, $this->data($profile));
        }

        $data = ProfileRules::normalise(array_intersect_key($operation->data, array_flip(ProfileService::PROFILE_FIELDS)));
        $validator = $this->validator->make($data, ProfileRules::profile());

        if ($validator->fails()) {
            /** @var array<string, list<string>> $errors */
            $errors = $validator->errors()->toArray();

            return SyncResult::rejected('validation_failed', $errors);
        }

        /** @var array<string, mixed> $valid */
        $valid = $validator->validated();
        $profile->fill($valid)->save();
        $profile->refresh();

        return SyncResult::applied($profile->version, $this->data($profile));
    }

    /**
     * @return array<string, mixed>
     */
    private function data(Profile $profile): array
    {
        return [
            'public_id' => $profile->public_id,
            'nickname' => $profile->nickname,
            'country_code' => $profile->country_code,
            'experience' => $profile->experience?->value,
            'fishing_from' => $profile->fishing_from?->value,
            'fishing_methods' => $profile->fishing_methods->map(fn(FishingMethod $m): string => $m->value)->values()->all(),
        ];
    }
}
