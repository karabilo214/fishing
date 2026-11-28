<?php

declare(strict_types=1);

namespace App\Modules\Auth\Domain\Models;

use Carbon\CarbonImmutable;
use Database\Factories\UserFactory;
use Illuminate\Contracts\Translation\HasLocalePreference;
use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Attributes\Hidden;
use Illuminate\Database\Eloquent\Attributes\UseFactory;
use Illuminate\Database\Eloquent\Concerns\HasUuids;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Foundation\Auth\User as Authenticatable;
use Illuminate\Notifications\Notifiable;
use Laravel\Sanctum\HasApiTokens;

/**
 * Account and credentials. Profile data belongs to the User module and references this id.
 *
 * @property string $id
 * @property string $email
 * @property ?CarbonImmutable $email_verified_at
 * @property ?string $password
 * @property string $locale
 * @property ?CarbonImmutable $blocked_at
 * @property ?CarbonImmutable $deletion_requested_at
 * @property ?CarbonImmutable $deletion_scheduled_for
 * @property CarbonImmutable $created_at
 * @property CarbonImmutable $updated_at
 */
#[Fillable(['email', 'password', 'locale'])]
#[Hidden(['password'])]
#[UseFactory(UserFactory::class)]
final class User extends Authenticatable implements HasLocalePreference
{
    /** @use HasApiTokens<AccessToken> */
    use HasApiTokens;

    /** @use HasFactory<UserFactory> */
    use HasFactory;

    use HasUuids;
    use Notifiable;

    /**
     * Accounts are authenticated with tokens only; there is no "remember me" cookie.
     *
     * @var string
     */
    protected $rememberTokenName = '';

    public function preferredLocale(): string
    {
        return $this->locale;
    }

    public function hasVerifiedEmail(): bool
    {
        return $this->email_verified_at !== null;
    }

    public function isDeletionPending(): bool
    {
        return $this->deletion_scheduled_for !== null;
    }

    public function isBlocked(): bool
    {
        return $this->blocked_at !== null;
    }

    /**
     * @return HasMany<UserIdentity, $this>
     */
    public function identities(): HasMany
    {
        return $this->hasMany(UserIdentity::class);
    }

    /**
     * @return HasMany<Device, $this>
     */
    public function devices(): HasMany
    {
        return $this->hasMany(Device::class);
    }

    /**
     * @return array<string, string>
     */
    protected function casts(): array
    {
        return [
            'email_verified_at' => 'immutable_datetime',
            'blocked_at' => 'immutable_datetime',
            'deletion_requested_at' => 'immutable_datetime',
            'deletion_scheduled_for' => 'immutable_datetime',
            'password' => 'hashed',
        ];
    }
}
