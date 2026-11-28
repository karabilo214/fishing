<?php

declare(strict_types=1);

namespace App\Modules\Admin\Domain\Models;

use App\Modules\Admin\Domain\Enums\AdminPermission;
use App\Modules\Admin\Domain\Enums\AdminRole;
use Carbon\CarbonImmutable;
use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Attributes\Hidden;
use Illuminate\Database\Eloquent\Casts\AsEnumCollection;
use Illuminate\Database\Eloquent\Concerns\HasUuids;
use Illuminate\Foundation\Auth\User as Authenticatable;
use Illuminate\Support\Collection;

/**
 * Admin panel account, separate from app users (decision of 28.11.2026).
 * Two-factor authentication is mandatory.
 *
 * @property string $id
 * @property string $email
 * @property string $name
 * @property string $password
 * @property Collection<int, AdminRole> $roles
 * @property ?string $two_factor_secret encrypted at rest
 * @property ?CarbonImmutable $two_factor_confirmed_at
 * @property ?int $two_factor_last_timestep last accepted code (replay protection)
 * @property ?CarbonImmutable $last_login_at
 * @property ?CarbonImmutable $disabled_at
 * @property CarbonImmutable $created_at
 */
#[Fillable(['email', 'name', 'password', 'roles'])]
#[Hidden(['password', 'two_factor_secret'])]
final class AdminUser extends Authenticatable
{
    use HasUuids;

    /**
     * @var string
     */
    protected $rememberTokenName = '';

    public function isDisabled(): bool
    {
        return $this->disabled_at !== null;
    }

    public function hasTwoFactor(): bool
    {
        return $this->two_factor_confirmed_at !== null;
    }

    public function hasRole(AdminRole $role): bool
    {
        return $this->roles->contains($role);
    }

    public function hasPermission(AdminPermission $permission): bool
    {
        return in_array($permission, $this->permissions(), true);
    }

    /**
     * @return list<AdminPermission>
     */
    public function permissions(): array
    {
        $permissions = [];

        foreach ($this->roles as $role) {
            foreach ($role->permissions() as $permission) {
                $permissions[$permission->value] = $permission;
            }
        }

        return array_values($permissions);
    }

    /**
     * @return array<string, string|object>
     */
    protected function casts(): array
    {
        return [
            'password' => 'hashed',
            'roles' => AsEnumCollection::of(AdminRole::class),
            'two_factor_secret' => 'encrypted',
            'two_factor_confirmed_at' => 'immutable_datetime',
            'two_factor_last_timestep' => 'integer',
            'last_login_at' => 'immutable_datetime',
            'disabled_at' => 'immutable_datetime',
        ];
    }
}
