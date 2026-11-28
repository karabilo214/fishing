<?php

declare(strict_types=1);

use Illuminate\Support\Facades\Context;
use Illuminate\Support\Facades\Route;

beforeEach(function (): void {
    Route::middleware('api')->get('api/v1/_test/context', fn() => ['request_id' => Context::get('request_id')]);
});

it('generates a request id and returns it in the response header', function (): void {
    $response = $this->getJson('/api/v1/_test/context')->assertOk();

    $id = $response->headers->get('X-Request-Id');

    expect($id)->toBeString()->toMatch('/^[0-9a-f-]{36}$/')
        ->and($response->json('request_id'))->toBe($id);
});

it('accepts a well-formed client request id', function (): void {
    $this->getJson('/api/v1/_test/context', ['X-Request-Id' => 'mobile-1234abcd'])
        ->assertHeader('X-Request-Id', 'mobile-1234abcd')
        ->assertJsonPath('request_id', 'mobile-1234abcd');
});

it('replaces a malformed client request id', function (): void {
    $response = $this->getJson('/api/v1/_test/context', ['X-Request-Id' => "bad id\n<script>"]);

    expect($response->headers->get('X-Request-Id'))->not->toContain('script');
});
