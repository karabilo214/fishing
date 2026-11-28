<?php

declare(strict_types=1);

use App\Modules\Auth\Domain\Models\User;
use App\Shared\Contracts\Operations\OperationContext;
use App\Shared\Contracts\Operations\OperationHandler;
use App\Shared\Contracts\Operations\Operations;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use App\Shared\Infrastructure\Operations\Operation;
use App\Shared\Infrastructure\Operations\OperationFinished;
use App\Shared\Infrastructure\Operations\OperationResource;
use App\Shared\Infrastructure\Operations\RunOperation;
use App\Shared\Security\ActorKey;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Event;
use Illuminate\Support\Facades\Queue;
use Illuminate\Support\Facades\Route;

/**
 * Test handler: echoes the payload, or fails in the requested way.
 */
final class EchoOperationHandler implements OperationHandler
{
    public function type(): string
    {
        return 'test.echo';
    }

    public function queue(): string
    {
        return 'default';
    }

    public function handle(OperationContext $context): array
    {
        return match ($context->payload['mode'] ?? 'ok') {
            'expected-failure' => throw ApiException::of(ErrorCode::Conflict),
            'crash' => throw new RuntimeException('provider timeout'),
            default => ['echo' => $context->payload['text'] ?? null, 'user' => $context->userId],
        };
    }
}

beforeEach(function (): void {
    $this->app->tag([EchoOperationHandler::class], OperationHandler::TAG);

    Route::middleware(['api', 'auth:sanctum', 'account.active'])->post('api/v1/_test/operations', function (Request $request) {
        /** @var User $user */
        $user = $request->user();

        return OperationResource::accepted(
            app(Operations::class)->start(ActorKey::identifier($user), 'test.echo', $request->only(['text', 'mode'])),
        );
    });

    $this->user = User::factory()->create(['email' => 'angler@example.com']);
    $this->headers = bearer($this->postJson('/api/v1/auth/login', [
        'email' => 'angler@example.com', 'password' => 'password', 'device' => device(),
    ])->json('data.access_token'));
});

it('accepts the operation with 202 and a status location', function (): void {
    Queue::fake();

    $response = $this->postJson('/api/v1/_test/operations', ['text' => 'pike'], $this->headers)
        ->assertStatus(202)
        ->assertJsonPath('data.type', 'test.echo')
        ->assertJsonPath('data.status', 'pending');

    $id = $response->json('data.id');
    $response->assertHeader('Location', "/api/v1/operations/{$id}");
    Queue::assertPushed(RunOperation::class, fn(RunOperation $job): bool => $job->operationId === $id);
});

it('runs the operation and returns the result', function (): void {
    Event::fake([OperationFinished::class]);

    $id = $this->postJson('/api/v1/_test/operations', ['text' => 'pike'], $this->headers)->json('data.id');

    $this->getJson("/api/v1/operations/{$id}", $this->headers)
        ->assertOk()
        ->assertJsonPath('data.status', 'succeeded')
        ->assertJsonPath('data.result.echo', 'pike')
        ->assertJsonPath('data.result.user', $this->user->id)
        ->assertJsonPath('data.error', null);

    Event::assertDispatched(OperationFinished::class, fn(OperationFinished $e): bool => $e->operationId === $id);
});

it('fails with the error code of an expected failure without retrying', function (): void {
    $id = $this->postJson('/api/v1/_test/operations', ['mode' => 'expected-failure'], $this->headers)->json('data.id');

    $this->getJson("/api/v1/operations/{$id}", $this->headers)
        ->assertJsonPath('data.status', 'failed')
        ->assertJsonPath('data.error.code', 'conflict');

    expect(Operation::query()->findOrFail($id)->attempts)->toBe(1);
});

it('marks the operation failed with an internal error after the last retry', function (): void {
    Queue::fake();
    $id = $this->postJson('/api/v1/_test/operations', ['mode' => 'crash'], $this->headers)->json('data.id');

    $job = new RunOperation($id);
    expect(fn() => $job->handle(app(App\Shared\Infrastructure\Operations\OperationService::class)))->toThrow(RuntimeException::class);
    $job->failed(new RuntimeException('provider timeout'));

    $this->getJson("/api/v1/operations/{$id}", $this->headers)
        ->assertJsonPath('data.status', 'failed')
        ->assertJsonPath('data.error.code', 'internal_error')
        ->assertDontSee('provider timeout');
});

it('does not reveal operations of another account (AC-008)', function (): void {
    $id = $this->postJson('/api/v1/_test/operations', ['text' => 'secret'], $this->headers)->json('data.id');

    User::factory()->create(['email' => 'other@example.com']);
    $other = bearer($this->postJson('/api/v1/auth/login', ['email' => 'other@example.com', 'password' => 'password', 'device' => device()])->json('data.access_token'));

    $this->getJson("/api/v1/operations/{$id}", $other)->assertNotFound()->assertJsonPath('code', 'not_found');
});

it('refuses to start an operation of an unknown type', function (): void {
    expect(fn() => app(Operations::class)->start($this->user->id, 'unknown.type'))
        ->toThrow(LogicException::class);
});
