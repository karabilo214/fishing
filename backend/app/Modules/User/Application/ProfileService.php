<?php

declare(strict_types=1);

namespace App\Modules\User\Application;

use App\Modules\Auth\Contracts\Accounts;
use App\Modules\User\Domain\Models\Preferences;
use App\Modules\User\Domain\Models\Profile;
use App\Modules\User\Domain\PublicId;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Database\UniqueConstraintViolationException;
use RuntimeException;

final readonly class ProfileService
{
    private const int PUBLIC_ID_ATTEMPTS = 10;

    /** Profile fields that may be changed through the API. */
    public const array PROFILE_FIELDS = ['nickname', 'country_code', 'experience', 'fishing_from', 'fishing_methods'];

    public function __construct(
        private ConnectionInterface $db,
        private Accounts $accounts,
    ) {}

    /**
     * Profile and preferences of the user, created with defaults on first access. Idempotent.
     */
    public function ensure(string $userId): ProfileData
    {
        $profile = Profile::query()->find($userId) ?? $this->createProfile($userId);
        // Database defaults (e.g. fishing_methods = []) are not hydrated on insert.
        $profile->refresh();

        $preferences = Preferences::query()->firstOrCreate(['user_id' => $userId], Preferences::DEFAULTS);

        return new ProfileData($profile, $preferences, $this->accounts->summary($userId)->locale);
    }

    /**
     * Partial update: only the given keys change.
     *
     * @param  array<string, mixed>  $profile  subset of PROFILE_FIELDS
     * @param  array<string, string>  $units  subset of Preferences unit columns
     */
    public function update(string $userId, array $profile, array $units, ?string $locale): ProfileData
    {
        $current = $this->ensure($userId);

        $this->db->transaction(function () use ($current, $profile, $units, $locale, $userId): void {
            $current->profile->fill($profile)->save();
            $current->preferences->fill($units)->save();

            if ($locale !== null) {
                $this->accounts->setLocale($userId, $locale);
            }
        });

        return $this->ensure($userId);
    }

    private function createProfile(string $userId): Profile
    {
        for ($attempt = 1; $attempt <= self::PUBLIC_ID_ATTEMPTS; $attempt++) {
            try {
                return $this->db->transaction(fn(): Profile => Profile::query()->create([
                    'user_id' => $userId,
                    'public_id' => PublicId::generate(),
                ]));
            } catch (UniqueConstraintViolationException) {
                // Either the public id collided (retry with a new one) or the profile was created concurrently.
                $existing = Profile::query()->find($userId);

                if ($existing !== null) {
                    return $existing;
                }
            }
        }

        throw new RuntimeException('Could not allocate a unique public id.');
    }
}
