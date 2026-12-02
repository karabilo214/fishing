<?php

declare(strict_types=1);

namespace App\Modules\Tackle\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

final readonly class PrivateTackleResponses
{
    /** @param Closure(Request):Response $next */
    public function handle(Request $request, Closure $next): Response
    {
        try {
            $response = $next($request);
        } catch (\Illuminate\Database\QueryException|\League\Flysystem\FilesystemException|\Symfony\Component\HttpFoundation\File\Exception\FileException) {
            // Driver exceptions can contain private paths or SQL owner bindings.
            throw \App\Shared\Exceptions\ApiException::of(\App\Shared\Exceptions\ErrorCode::ServiceUnavailable);
        }
        $response->headers->set('Cache-Control', 'private, no-store');
        $response->headers->set('X-Content-Type-Options', 'nosniff');
        return $response;
    }
}
