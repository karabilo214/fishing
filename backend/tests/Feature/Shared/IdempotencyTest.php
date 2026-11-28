<?php

declare(strict_types=1);

use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Route;

beforeEach(function (): void {
    $this->executions = 0;

    Route::middleware(['api', 'idempotent'])->post('api/v1/_test/items', function (Request $request) {
        $this->executions++;

        return response()->json(['id' => $this->executions, 'name' => $request->input('name')], 201)
            ->header('Location', '/api/v1/_test/items/' . $this->executions);
    });

    Route::middleware(['api', 'idempotent:required'])->post('api/v1/_test/strict', fn() => ['ok' => true]);

    Route::middleware(['api', 'idempotent'])->post('api/v1/_test/failing', function (): void {
        $this->executions++;
        abort(503);
    });
});

it('executes the action once and replays the stored response for a repeated key', function (): void {
    $headers = ['Idempotency-Key' => 'key-0000000001'];

    $first = $this->postJson('/api/v1/_test/items', ['name' => 'Pike'], $headers)->assertCreated();
    $second = $this->postJson('/api/v1/_test/items', ['name' => 'Pike'], $headers)->assertCreated();

    expect($this->executions)->toBe(1)
        ->and($second->json())->toBe($first->json())
        ->and($second->headers->get('Location'))->toBe('/api/v1/_test/items/1')
        ->and($second->headers->get('Idempotent-Replayed'))->toBe('true')
        ->and($first->headers->has('Idempotent-Replayed'))->toBeFalse();
});

it('executes requests with different keys independently', function (): void {
    $this->postJson('/api/v1/_test/items', ['name' => 'Pike'], ['Idempotency-Key' => 'key-0000000001']);
    $this->postJson('/api/v1/_test/items', ['name' => 'Pike'], ['Idempotency-Key' => 'key-0000000002']);

    expect($this->executions)->toBe(2);
});

it('rejects reuse of a key with a different payload', function (): void {
    $headers = ['Idempotency-Key' => 'key-0000000001'];

    $this->postJson('/api/v1/_test/items', ['name' => 'Pike'], $headers);

    $this->postJson('/api/v1/_test/items', ['name' => 'Perch'], $headers)
        ->assertStatus(422)
        ->assertJsonPath('code', 'idempotency_key_reused');

    expect($this->executions)->toBe(1);
});

it('rejects a request while the same key is still being processed', function (): void {
    $key = 'key-0000000001';
    $storageKey = 'idempotency:' . hash('sha256', 'ip:127.0.0.1|' . $key);

    Cache::lock($storageKey . ':lock', 60)->get();

    $this->postJson('/api/v1/_test/items', ['name' => 'Pike'], ['Idempotency-Key' => $key])
        ->assertStatus(409)
        ->assertJsonPath('code', 'idempotency_key_in_flight');

    expect($this->executions)->toBe(0);
});

it('does not store server errors so the client can retry', function (): void {
    $headers = ['Idempotency-Key' => 'key-0000000001'];

    $this->postJson('/api/v1/_test/failing', [], $headers)->assertStatus(503);
    $this->postJson('/api/v1/_test/failing', [], $headers)->assertStatus(503);

    expect($this->executions)->toBe(2);
});

it('requires the key on strict endpoints', function (): void {
    $this->postJson('/api/v1/_test/strict')
        ->assertStatus(400)
        ->assertJsonPath('code', 'idempotency_key_required');
});

it('rejects malformed keys', function (): void {
    $this->postJson('/api/v1/_test/items', [], ['Idempotency-Key' => 'short'])
        ->assertStatus(400)
        ->assertJsonPath('code', 'idempotency_key_invalid');
});

it('ignores the header on safe methods', function (): void {
    Route::middleware(['api', 'idempotent:required'])->get('api/v1/_test/read', fn() => ['ok' => true]);

    $this->getJson('/api/v1/_test/read')->assertOk();
});
