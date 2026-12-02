<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

it('rejects every unauthenticated paid recommendation entry point before reserving or calling AI', function (string $path, bool $ranking): void {
    $this->postJson('/api/v1/' . $path, [
        $ranking ? 'waterbody_ids' : 'waterbody_id' => $ranking ? [(string) Str::uuid()] : (string) Str::uuid(),
        'date' => '2026-12-02', 'timezone' => 'UTC', 'language' => 'ru',
    ], ['Idempotency-Key' => (string) Str::uuid()])->assertUnauthorized();
    expect(DB::table('operations')->count())->toBe(0)->and(DB::table('quota_reservations')->count())->toBe(0)
        ->and(DB::table('ai_provider_calls')->count())->toBe(0);
})->with([['recommendations/generate', false], ['recommendations/ranking/generate', true]]);

it('accepts system IANA timezone aliases for a signed-in mobile reader', function (string $zone): void {
    $user = User::factory()->create();
    $headers = bearer($this->postJson('/api/v1/auth/login', ['email' => $user->email, 'password' => 'password', 'device' => device()])->json('data.access_token'));
    $query = ['waterbody_id' => (string) Str::uuid(), 'date' => '2026-12-02', 'timezone' => $zone, 'language' => 'ru'];
    $this->getJson('/api/v1/recommendations?' . http_build_query($query), $headers)->assertOk()->assertJsonPath('data', null);
})->with(['Etc/UTC', 'Europe/Kiev', 'Asia/Calcutta']);

it('rejects a mobile account-binding mismatch before a paid operation is recorded', function (): void {
    $user = User::factory()->create();
    $headers = bearer($this->postJson('/api/v1/auth/login', ['email' => $user->email, 'password' => 'password', 'device' => device()])->json('data.access_token'));
    $this->postJson(
        '/api/v1/recommendations/generate',
        ['waterbody_id' => (string) Str::uuid(),
            'date' => '2026-12-02', 'timezone' => 'UTC', 'language' => 'ru'],
        [...$headers, 'Idempotency-Key' => (string) Str::uuid(), 'X-Account-Scope' => hash('sha256', (string) Str::uuid())],
    )->assertForbidden();
    expect(DB::table('operations')->count())->toBe(0)->and(DB::table('quota_reservations')->count())->toBe(0);
    $this->getJson(
        '/api/v1/recommendations?' . http_build_query(['waterbody_id' => (string) Str::uuid(),
            'date' => '2026-12-02', 'timezone' => 'UTC', 'language' => 'ru']),
        [...$headers, 'X-Account-Scope' => hash('sha256', $user->id)],
    )->assertOk();
});


it('rejects offsets, ambiguous abbreviations and unknown timezone names', function (string $zone): void {
    expect(App\Shared\Contracts\Recommendation\IanaTimezone::accepts($zone))->toBeFalse();
})->with(['+03:00', 'EST', 'GMT+3', 'Mars/Olympus', 'Europe/Kiev trailing']);


it('resolves legacy timezone names to the same seasonal clock rules', function (string $alias, string $current): void {
    $zone = App\Shared\Contracts\Recommendation\IanaTimezone::resolve($alias);
    expect($zone)->not->toBeNull();
    foreach (['2026-01-01T12:00:00Z', '2026-07-01T12:00:00Z'] as $date) {
        $instant = new DateTimeImmutable($date);
        expect($zone->getOffset($instant))->toBe((new DateTimeZone($current))->getOffset($instant));
    }
})->with([['Europe/Kiev', 'Europe/Kyiv'], ['Asia/Calcutta', 'Asia/Kolkata']]);
