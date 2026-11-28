<?php

declare(strict_types=1);

namespace App\Modules\Auth\Application;

use App\Modules\Auth\Contracts\Accounts;
use App\Modules\Auth\Contracts\Data\AccountPage;
use App\Modules\Auth\Contracts\Data\AccountSummary;
use App\Modules\Auth\Domain\Models\User;
use App\Modules\Auth\Domain\Models\UserIdentity;
use Carbon\CarbonImmutable;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Support\Str;
use InvalidArgumentException;

final readonly class AccountsService implements Accounts
{
    public function __construct(private SessionManager $sessions) {}

    public function summary(string $userId): AccountSummary
    {
        return $this->toSummary($this->withRelations(User::query())->findOrFail($userId));
    }

    public function search(?string $query, ?string $cursor, int $limit): AccountPage
    {
        $builder = $this->withRelations(User::query())
            ->orderByDesc('created_at')
            ->orderByDesc('id');

        $query = $query !== null ? trim($query) : '';

        if ($query !== '') {
            Str::isUuid($query)
                ? $builder->whereKey($query)
                : $builder->where('email', 'ilike', '%' . str_replace(['%', '_'], ['\\%', '\\_'], mb_strtolower($query)) . '%');
        }

        $page = $builder->cursorPaginate($limit, ['*'], 'cursor', $cursor);

        return new AccountPage(
            array_values(array_map($this->toSummary(...), $page->items())),
            $page->nextCursor()?->encode(),
        );
    }

    public function block(string $userId): void
    {
        $user = User::query()->findOrFail($userId);
        $user->blocked_at ??= CarbonImmutable::now();
        $user->save();
        $this->sessions->revokeAll($user);
    }

    public function unblock(string $userId): void
    {
        User::query()->whereKey($userId)->update(['blocked_at' => null]);
    }

    /**
     * @param  Builder<User>  $query
     * @return Builder<User>
     */
    private function withRelations(Builder $query): Builder
    {
        return $query->with('identities')->withCount([
            'devices' => static function (Builder $devices): void {
                $devices->whereNull('revoked_at');
            },
        ]);
    }

    private function toSummary(User $user): AccountSummary
    {
        return new AccountSummary(
            id: $user->id,
            email: $user->email,
            emailVerified: $user->hasVerifiedEmail(),
            hasPassword: $user->password !== null,
            locale: $user->locale,
            createdAt: $user->created_at,
            blockedAt: $user->blocked_at,
            deletionScheduledFor: $user->deletion_scheduled_for,
            identityProviders: array_values($user->identities->map(static fn(UserIdentity $i): string => $i->provider)->all()),
            activeDevices: is_numeric($count = $user->getAttribute('devices_count')) ? (int) $count : 0,
        );
    }

    public function setLocale(string $userId, string $locale): void
    {
        if (! in_array($locale, self::LOCALES, true)) {
            throw new InvalidArgumentException("Unsupported locale [{$locale}].");
        }

        User::query()->whereKey($userId)->update(['locale' => $locale]);
    }
}
