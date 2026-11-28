<?php

declare(strict_types=1);

namespace App\Modules\Admin\Http\Resources;

use App\Modules\Admin\Domain\Enums\AdminPermission;
use App\Modules\Admin\Domain\Enums\AdminRole;
use App\Modules\Admin\Domain\Models\AdminUser;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * @property AdminUser $resource
 */
final class AdminResource extends JsonResource
{
    public function __construct(AdminUser $admin)
    {
        parent::__construct($admin);
    }

    /**
     * @return array<string, mixed>
     */
    public function toArray(Request $request): array
    {
        $admin = $this->resource;

        return [
            'id' => $admin->id,
            'email' => $admin->email,
            'name' => $admin->name,
            'roles' => $admin->roles->map(fn(AdminRole $r): string => $r->value)->values()->all(),
            'permissions' => array_map(fn(AdminPermission $p): string => $p->value, $admin->permissions()),
            'two_factor_enabled' => $admin->hasTwoFactor(),
            'disabled' => $admin->isDisabled(),
            'last_login_at' => $admin->last_login_at?->toAtomString(),
            'created_at' => $admin->created_at->toAtomString(),
        ];
    }
}
