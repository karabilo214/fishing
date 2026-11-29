<?php

declare(strict_types=1);

use Illuminate\Http\JsonResponse;
use Illuminate\Testing\TestResponse;
use PHPUnit\Framework\AssertionFailedError;
use Tests\Support\OpenApiContract;

it('rejects responses that violate the committed schema', function (array $body): void {
    $response = TestResponse::fromBaseResponse(new JsonResponse($body));

    expect(fn() => OpenApiContract::assertResponse($response, 'get', '/profile'))
        ->toThrow(AssertionFailedError::class);
})->with([
    'missing envelope' => [[]],
    'wrong envelope type' => [['data' => 'profile']],
    'missing nested fields' => [['data' => ['public_id' => 'ABC234']]],
]);

it('rejects an undocumented response media type', function (): void {
    $response = TestResponse::fromBaseResponse(new JsonResponse(['data' => []], headers: ['Content-Type' => 'text/plain']));

    expect(fn() => OpenApiContract::assertResponse($response, 'get', '/profile'))
        ->toThrow(AssertionFailedError::class, 'Undocumented media type');
});

it('does not use the error fallback for an undocumented success status', function (): void {
    $response = TestResponse::fromBaseResponse(new JsonResponse(['data' => []], 201));

    expect(fn() => OpenApiContract::assertResponse($response, 'get', '/profile'))
        ->toThrow(AssertionFailedError::class, 'Undocumented response');
});

it('rejects a problem status that differs from the HTTP status', function (): void {
    $response = TestResponse::fromBaseResponse(new JsonResponse([
        'type' => 'about:blank', 'title' => 'Missing', 'status' => 403,
        'instance' => '/api/v1/profile', 'code' => 'not_found', 'request_id' => 'test',
    ], 404, ['Content-Type' => 'application/problem+json']));

    expect(fn() => OpenApiContract::assertResponse($response, 'get', '/profile'))
        ->toThrow(AssertionFailedError::class);
});
