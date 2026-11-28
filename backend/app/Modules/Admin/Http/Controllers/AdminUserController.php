<?php

declare(strict_types=1);

namespace App\Modules\Admin\Http\Controllers;

use App\Modules\Admin\Domain\AdminErrorCode;
use App\Modules\Admin\Domain\Enums\AdminRole;
use App\Modules\Admin\Domain\Models\AdminUser;
use App\Modules\Admin\Http\CurrentAdmin;
use App\Modules\Admin\Http\Resources\AdminResource;
use App\Shared\Contracts\Audit\AuditTrail;
use Carbon\CarbonImmutable;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\AnonymousResourceCollection;
use Illuminate\Validation\Rule;
use Illuminate\Validation\Rules\Password;

/**
 * Admin accounts (Super Admin only).
 */
final readonly class AdminUserController
{
    public function __construct(private AuditTrail $audit) {}

    public function index(): AnonymousResourceCollection
    {
        return AdminResource::collection(
            AdminUser::query()->orderBy('email')->get()->map(fn(AdminUser $a): AdminResource => new AdminResource($a)),
        );
    }

    /**
     * Creates an admin with an initial password; the authenticator is enrolled at first sign-in.
     */
    public function store(Request $request): JsonResponse
    {
        $request->validate([
            'email' => ['required', 'string', 'email:rfc', 'max:255', Rule::unique('admin_users', 'email')],
            'name' => ['required', 'string', 'max:100'],
            'password' => ['required', 'string', Password::min(12)->uncompromised()],
            'roles' => ['required', 'array', 'min:1'],
            'roles.*' => ['distinct', Rule::enum(AdminRole::class)],
        ]);

        $roles = $this->roles($request);
        $admin = AdminUser::query()->create([
            'email' => mb_strtolower($request->string('email')->toString()),
            'name' => $request->string('name')->toString(),
            'password' => $request->string('password')->toString(),
            'roles' => $roles,
        ]);
        $this->audit->record('admin.admin.created', 'admin', $admin->id, ['roles' => $this->roleValues($roles)]);

        return (new AdminResource($admin))->response()->setStatusCode(201);
    }

    public function update(Request $request, string $admin): AdminResource
    {
        $request->validate([
            'name' => ['sometimes', 'string', 'max:100'],
            'roles' => ['sometimes', 'array', 'min:1'],
            'roles.*' => ['distinct', Rule::enum(AdminRole::class)],
            'disabled' => ['sometimes', 'boolean'],
        ]);
        $target = AdminUser::query()->findOrFail($admin);
        $self = CurrentAdmin::of($request)->id === $target->id;
        $roles = $request->has('roles') ? $this->roles($request) : null;
        $disable = $request->has('disabled') ? $request->boolean('disabled') : null;

        // Protect against locking everyone out of the panel.
        if ($self && ($disable === true || ($roles !== null && ! in_array(AdminRole::SuperAdmin, $roles, true)))) {
            throw AdminErrorCode::CannotChangeSelf->exception();
        }

        if ($request->has('name')) {
            $target->name = $request->string('name')->toString();
        }
        if ($roles !== null) {
            $target->roles = collect($roles);
        }
        if ($disable !== null) {
            $target->disabled_at = $disable ? CarbonImmutable::now() : null;
        }
        $target->save();
        $this->audit->record('admin.admin.updated', 'admin', $target->id, array_filter([
            'roles' => $roles !== null ? $this->roleValues($roles) : null,
            'disabled' => $disable,
        ], static fn(mixed $v): bool => $v !== null));

        return new AdminResource($target);
    }

    /**
     * @return list<AdminRole>
     */
    private function roles(Request $request): array
    {
        /** @var list<string> $values */
        $values = array_values(array_filter((array) $request->input('roles', []), is_string(...)));

        return array_map(static fn(string $r): AdminRole => AdminRole::from($r), $values);
    }

    /**
     * @param  list<AdminRole>  $roles
     * @return list<string>
     */
    private function roleValues(array $roles): array
    {
        return array_map(static fn(AdminRole $r): string => $r->value, $roles);
    }

    /**
     * Forces the admin to enrol a new authenticator at the next sign-in (lost phone).
     */
    public function resetTwoFactor(string $admin): AdminResource
    {
        $target = AdminUser::query()->findOrFail($admin);
        $target->two_factor_secret = null;
        $target->two_factor_confirmed_at = null;
        $target->two_factor_last_timestep = null;
        $target->save();
        $this->audit->record('admin.admin.two_factor_reset', 'admin', $target->id);

        return new AdminResource($target);
    }
}
