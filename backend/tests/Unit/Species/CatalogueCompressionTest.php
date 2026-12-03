<?php

declare(strict_types=1);

use App\Modules\Species\Http\Middleware\CompressCatalogueJson;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

it('preserves existing vary fields and weakens a representation-specific ETag', function (): void {
    $request = Request::create('/api/v1/species', 'GET', server: ['HTTP_ACCEPT_ENCODING' => 'gzip;q=0.5']);
    $response = (new CompressCatalogueJson())->handle($request, static fn(): Response => new Response(str_repeat('x', 2048), 200, ['Content-Type' => 'application/json','Vary' => 'Origin','ETag' => '"identity-tag"']));
    expect($response->getVary())->toBe(['Origin','Accept-Encoding'])->and($response->getEtag())->toBe('W/"identity-tag"')->and(gzdecode($response->getContent()))->toBe(str_repeat('x', 2048));
});

it('leaves small non-JSON and error payloads uncompressed', function (string $type, int $status, int $bytes): void {
    $request = Request::create('/api/v1/species', 'GET', server: ['HTTP_ACCEPT_ENCODING' => 'gzip']);
    $response = (new CompressCatalogueJson())->handle($request, static fn(): Response => new Response(str_repeat('x', $bytes), $status, ['Content-Type' => $type]));
    expect($response->headers->has('Content-Encoding'))->toBeFalse()->and($response->getContent())->toBe(str_repeat('x', $bytes));
})->with([['application/json',200,100],['text/plain',200,2048],['application/json',503,2048]]);
