<?php

declare(strict_types=1);

use App\Modules\Auth\Contracts\Events\UserRegistered;
use App\Modules\Auth\Domain\Models\User;
use App\Modules\User\Domain\Models\Profile;
use Illuminate\Support\Facades\Notification;

beforeEach(function (): void {
    $this->user = User::factory()->create(['email' => 'angler@example.com']);
    $this->headers = bearer($this->postJson('/api/v1/auth/login', [
        'email' => 'angler@example.com', 'password' => 'password', 'device' => device(),
    ])->json('data.access_token'));
});

it('creates a profile with a public id and metric defaults on registration', function (): void {
    Notification::fake();

    $this->postJson('/api/v1/auth/register', ['email' => 'new@example.com', 'password' => 'Fish-a1b2c3d4', 'device' => device()])
        ->assertCreated();

    $userId = User::query()->where('email', 'new@example.com')->value('id');
    $profile = Profile::query()->findOrFail($userId);

    expect($profile->public_id)->toMatch('/^[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{6}$/');
});

it('handles a repeated registration event without creating a second profile', function (): void {
    $event = new UserRegistered($this->user->id, 'en');

    event($event);
    event($event);

    expect(Profile::query()->where('user_id', $this->user->id)->count())->toBe(1);
});

it('returns the own profile with metric units by default', function (): void {
    $this->getJson('/api/v1/profile', $this->headers)
        ->assertOk()
        ->assertJsonPath('data.nickname', null)
        ->assertJsonPath('data.locale', 'en')
        ->assertJsonPath('data.units', [
            'length' => 'm', 'distance' => 'km', 'weight' => 'kg',
            'temperature' => 'c', 'speed' => 'm_s', 'pressure' => 'hpa',
        ])
        ->assertJsonPath('data.fishing_methods', [])
        ->assertJsonStructure(['data' => ['public_id', 'country_code', 'experience', 'fishing_from']]);
});

it('keeps the public id stable', function (): void {
    $first = $this->getJson('/api/v1/profile', $this->headers)->json('data.public_id');
    $second = $this->getJson('/api/v1/profile', $this->headers)->json('data.public_id');

    expect($second)->toBe($first);
});

it('updates only the given fields', function (): void {
    $this->patchJson('/api/v1/profile', [
        'nickname' => '  Щука_42 ',
        'country_code' => 'de',
        'experience' => 'amateur',
        'fishing_from' => 'boat',
        'units' => ['length' => 'ft', 'pressure' => 'mmhg'],
    ], $this->headers)
        ->assertOk()
        ->assertJsonPath('data.nickname', 'Щука_42')
        ->assertJsonPath('data.country_code', 'DE')
        ->assertJsonPath('data.experience', 'amateur')
        ->assertJsonPath('data.fishing_from', 'boat')
        ->assertJsonPath('data.units.length', 'ft')
        ->assertJsonPath('data.units.pressure', 'mmhg')
        ->assertJsonPath('data.units.distance', 'km');

    $this->patchJson('/api/v1/profile', ['experience' => 'experienced'], $this->headers)
        ->assertOk()
        ->assertJsonPath('data.nickname', 'Щука_42')
        ->assertJsonPath('data.experience', 'experienced');
});

it('stores the preferred fishing methods', function (): void {
    $this->patchJson('/api/v1/profile', ['fishing_methods' => ['spinning', 'ice']], $this->headers)
        ->assertOk()
        ->assertJsonPath('data.fishing_methods', ['spinning', 'ice']);

    $this->patchJson('/api/v1/profile', ['fishing_methods' => []], $this->headers)
        ->assertOk()
        ->assertJsonPath('data.fishing_methods', []);
});

it('clears optional fields with null or an empty string', function (): void {
    $this->patchJson('/api/v1/profile', ['nickname' => 'Pike', 'country_code' => 'NO'], $this->headers);

    $this->patchJson('/api/v1/profile', ['nickname' => null, 'country_code' => ''], $this->headers)
        ->assertOk()
        ->assertJsonPath('data.nickname', null)
        ->assertJsonPath('data.country_code', null);
});

it('changes the account language used for e-mails', function (): void {
    $this->patchJson('/api/v1/profile', ['locale' => 'uk'], $this->headers)
        ->assertOk()
        ->assertJsonPath('data.locale', 'uk');

    expect($this->user->fresh()?->locale)->toBe('uk');
});

it('validates the update', function (array $payload, string $field): void {
    $this->patchJson('/api/v1/profile', $payload, $this->headers)
        ->assertStatus(422)
        ->assertJsonStructure(['errors' => [$field]]);
})->with([
    'nickname too short' => [['nickname' => 'a'], 'nickname'],
    'nickname with symbols' => [['nickname' => '<script>'], 'nickname'],
    'nickname too long' => [['nickname' => str_repeat('a', 33)], 'nickname'],
    'country not ISO' => [['country_code' => 'Germany'], 'country_code'],
    'unknown experience' => [['experience' => 'guru'], 'experience'],
    'unknown fishing place' => [['fishing_from' => 'pier'], 'fishing_from'],
    'unsupported locale' => [['locale' => 'fr'], 'locale'],
    'unknown fishing method' => [['fishing_methods' => ['dynamite']], 'fishing_methods.0'],
    'duplicate fishing method' => [['fishing_methods' => ['fly', 'fly']], 'fishing_methods.0'],
    'unknown unit' => [['units' => ['length' => 'yard']], 'units.length'],
    'unknown unit kind' => [['units' => ['volume' => 'l']], 'units'],
]);

it('requires a verified email', function (): void {
    User::factory()->unverified()->create(['email' => 'unverified@example.com']);
    $token = $this->postJson('/api/v1/auth/login', ['email' => 'unverified@example.com', 'password' => 'password', 'device' => device()])
        ->json('data.access_token');

    $this->getJson('/api/v1/profile', bearer($token))->assertForbidden()->assertJsonPath('code', 'auth_email_not_verified');
});
