<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use Tests\Support\OpenApiContract;

beforeEach(function (): void {
    User::factory()->create(['email' => 'contract@example.test']);
    $response = $this->postJson('/api/v1/auth/login', [
        'email' => 'contract@example.test', 'password' => 'password', 'device' => device(),
    ])->assertOk();
    OpenApiContract::assertResponse($response, 'post', '/auth/login');
    $this->headers = bearer($response->json('data.access_token'));
});

it('matches the generated contract for profile and bootstrap', function (string $path): void {
    OpenApiContract::assertResponse($this->getJson('/api/v1' . $path, $this->headers)->assertOk(), 'get', $path);
})->with(['/profile', '/bootstrap', '/sync/pull']);

it('matches the generated contract for profile changes', function (): void {
    OpenApiContract::assertResponse($this->patchJson('/api/v1/profile', [
        'nickname' => 'Contract', 'units' => ['length' => 'ft'],
    ], $this->headers)->assertOk(), 'patch', '/profile');
});

it('documents authentication errors as problem details', function (): void {
    OpenApiContract::assertResponse($this->getJson('/api/v1/profile')->assertUnauthorized(), 'get', '/profile');
});

it('documents field validation errors as problem details', function (): void {
    OpenApiContract::assertResponse($this->patchJson('/api/v1/profile', ['nickname' => 'x'], $this->headers)->assertUnprocessable(), 'patch', '/profile');
});
