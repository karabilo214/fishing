<?php

declare(strict_types=1);

namespace App\Modules\Admin\Http\Controllers;

use App\Modules\Auth\Contracts\Accounts;
use App\Modules\Auth\Contracts\Data\AccountSummary;
use App\Shared\Contracts\Audit\AuditTrail;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/**
 * App users in the admin panel (spec §28: users and blocks).
 */
final readonly class UserController
{
    public function __construct(
        private Accounts $accounts,
        private AuditTrail $audit,
    ) {}

    /**
     * Search by email fragment or exact user id; cursor pagination, newest first.
     */
    public function index(Request $request): JsonResponse
    {
        $request->validate([
            'q' => ['nullable', 'string', 'max:255'],
            'cursor' => ['nullable', 'string', 'max:512'],
            'per_page' => ['nullable', 'integer', 'min:1', 'max:100'],
        ]);

        $page = $this->accounts->search(
            $request->filled('q') ? $request->string('q')->toString() : null,
            $request->filled('cursor') ? $request->string('cursor')->toString() : null,
            $request->integer('per_page', 25),
        );

        return new JsonResponse([
            'data' => array_map($this->present(...), $page->accounts),
            'meta' => ['next_cursor' => $page->nextCursor],
        ]);
    }

    public function show(string $user): JsonResponse
    {
        $this->audit->record('admin.user.viewed', 'user', $user);

        return new JsonResponse(['data' => $this->present($this->accounts->summary($user))]);
    }

    public function block(Request $request, string $user): JsonResponse
    {
        $request->validate(['reason' => ['required', 'string', 'min:3', 'max:500']]);

        $this->accounts->block($user);
        $this->audit->record('admin.user.blocked', 'user', $user, ['reason' => $request->string('reason')->toString()]);

        return new JsonResponse(['data' => $this->present($this->accounts->summary($user))]);
    }

    public function unblock(string $user): JsonResponse
    {
        $this->accounts->unblock($user);
        $this->audit->record('admin.user.unblocked', 'user', $user);

        return new JsonResponse(['data' => $this->present($this->accounts->summary($user))]);
    }

    /**
     * @return array<string, mixed>
     */
    private function present(AccountSummary $a): array
    {
        return [
            'id' => $a->id,
            'email' => $a->email,
            'email_verified' => $a->emailVerified,
            'locale' => $a->locale,
            'sign_in_methods' => array_values(array_filter([$a->hasPassword ? 'password' : null, ...$a->identityProviders])),
            'active_devices' => $a->activeDevices,
            'blocked_at' => $a->blockedAt?->format(DATE_ATOM),
            'deletion_scheduled_for' => $a->deletionScheduledFor?->format(DATE_ATOM),
            'created_at' => $a->createdAt?->format(DATE_ATOM),
        ];
    }
}
