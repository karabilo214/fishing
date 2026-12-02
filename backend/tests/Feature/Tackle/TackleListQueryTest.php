<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Modules\Tackle\Application\TackleStore;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;

it('accepts standard query booleans and legacy numeric values for archived inventory', function (string $query, int $count): void {
    Http::preventStrayRequests();
    $owner = User::factory()->create();
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', ['email' => $owner->email, 'password' => 'password', 'device' => device()])->json('data.access_token')));
    $store = app(TackleStore::class);
    $store->create($owner->id, (string) Str::uuid(), ['category' => 'rods', 'name' => 'Active']);
    $store->create($owner->id, (string) Str::uuid(), ['category' => 'other', 'name' => 'Archived', 'archived' => true]);
    $this->getJson('/api/v1/tackle?include_archived=' . $query)->assertOk()->assertJsonCount($count, 'data');
    Http::assertNothingSent();
})->with(['true' => ['true', 2], 'false' => ['false', 1], 'one' => ['1', 2], 'zero' => ['0', 1]]);

it('rejects unknown archived query text', function (): void {
    Http::preventStrayRequests();
    $owner = User::factory()->create();
    $this->withHeaders(bearer($this->postJson('/api/v1/auth/login', ['email' => $owner->email, 'password' => 'password', 'device' => device()])->json('data.access_token')));
    $this->getJson('/api/v1/tackle?include_archived=unknown')->assertUnprocessable()->assertJsonPath('code', 'validation_failed');
    Http::assertNothingSent();
});
