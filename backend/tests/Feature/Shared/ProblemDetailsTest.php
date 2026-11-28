<?php

declare(strict_types=1);

use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Illuminate\Auth\Access\AuthorizationException;
use Illuminate\Auth\AuthenticationException;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Route;

beforeEach(function (): void {
    Route::middleware('api')->prefix('api/v1/_test')->group(function (): void {
        Route::post('validation', fn(Request $request) => $request->validate(['name' => ['required', 'string']]));
        Route::get('unauthenticated', fn() => throw new AuthenticationException());
        Route::get('forbidden', fn() => throw new AuthorizationException('Secret policy detail'));
        Route::get('api-exception', fn() => throw ApiException::of(ErrorCode::Conflict, 'Already exists.'));
        Route::get('crash', fn() => throw new RuntimeException('Database password is hunter2'));
    });
});

it('renders validation errors as problem details with field errors', function (): void {
    $this->postJson('/api/v1/_test/validation', [])
        ->assertStatus(422)
        ->assertHeader('Content-Type', 'application/problem+json')
        ->assertJson([
            'type' => 'about:blank',
            'status' => 422,
            'code' => 'validation_failed',
            'instance' => '/api/v1/_test/validation',
        ])
        ->assertJsonStructure(['title', 'request_id', 'errors' => ['name']]);
});

it('maps framework exceptions to stable error codes', function (string $uri, int $status, string $code): void {
    $this->getJson($uri)
        ->assertStatus($status)
        ->assertJsonPath('code', $code);
})->with([
    'unauthenticated' => ['/api/v1/_test/unauthenticated', 401, 'unauthenticated'],
    'forbidden' => ['/api/v1/_test/forbidden', 403, 'forbidden'],
    'unknown route' => ['/api/v1/_test/does-not-exist', 404, 'not_found'],
    'api exception' => ['/api/v1/_test/api-exception', 409, 'conflict'],
]);

it('does not leak authorization details', function (): void {
    $this->getJson('/api/v1/_test/forbidden')
        ->assertJsonMissingPath('detail')
        ->assertDontSee('Secret policy detail');
});

it('hides internal error details when debug is off', function (): void {
    config(['app.debug' => false]);
    $this->app->forgetInstance(App\Shared\Infrastructure\Http\ProblemDetailsRenderer::class);

    $this->getJson('/api/v1/_test/crash')
        ->assertStatus(500)
        ->assertJsonPath('code', 'internal_error')
        ->assertJsonMissingPath('debug')
        ->assertDontSee('hunter2');
});

it('returns 429 with Retry-After when the rate limit is exceeded', function (): void {
    config(['api.rate_limit.per_minute' => 2]);

    $this->getJson('/api/v1/_test/api-exception');
    $this->getJson('/api/v1/_test/api-exception');

    $this->getJson('/api/v1/_test/api-exception')
        ->assertStatus(429)
        ->assertJsonPath('code', 'too_many_requests')
        ->assertHeader('Retry-After');
});
