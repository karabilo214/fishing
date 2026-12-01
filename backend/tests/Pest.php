<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\Auth\Infrastructure\Notifications\OneTimeCodeNotification;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Notification;
use Tests\TestCase;

pest()->extend(TestCase::class)
    ->use(RefreshDatabase::class)
    ->in('Feature');

pest()->extend(TestCase::class)
    ->use(Illuminate\Foundation\Testing\DatabaseMigrations::class)
    ->in('Integration');

/**
 * Names of all backend modules (directories under app/Modules).
 *
 * @return list<string>
 */
function modules(): array
{
    $directories = glob(dirname(__DIR__) . '/app/Modules/*', GLOB_ONLYDIR) ?: [];

    return array_map(basename(...), $directories);
}

/**
 * Device payload sent with every sign-in request.
 *
 * @return array{name: string, platform: string, app_version: string}
 */
function device(string $name = 'Pixel 9'): array
{
    return ['name' => $name, 'platform' => 'android', 'app_version' => '1.0.0'];
}

/**
 * The last one-time code e-mailed to the user (requires Notification::fake()).
 */
function lastCodeSentTo(User $user): string
{
    $code = null;

    Notification::assertSentTo($user, OneTimeCodeNotification::class, function (OneTimeCodeNotification $n) use (&$code): bool {
        $code = $n->code;

        return true;
    });

    return (string) $code;
}

/**
 * Bearer header for an access token.
 *
 * @return array{Authorization: string}
 */
function bearer(string $accessToken): array
{
    return ['Authorization' => 'Bearer ' . $accessToken];
}
