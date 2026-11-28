<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Illuminate\Log\Context\Repository as ContextRepository;
use Illuminate\Support\Str;
use Symfony\Component\HttpFoundation\Response;

/**
 * Correlation id for every request.
 *
 * Accepts a well-formed client X-Request-Id (so mobile logs can be matched with server logs),
 * otherwise generates one. The id is put into the log context (and therefore into every log line
 * and every job dispatched during the request) and echoed back in the response header.
 */
final readonly class AssignRequestId
{
    public const string HEADER = 'X-Request-Id';

    private const string ALLOWED_FORMAT = '/^[A-Za-z0-9._:-]{8,128}$/';

    public function __construct(private ContextRepository $context) {}

    /**
     * @param  Closure(Request): Response  $next
     */
    public function handle(Request $request, Closure $next): Response
    {
        $incoming = $request->headers->get(self::HEADER);

        $requestId = is_string($incoming) && preg_match(self::ALLOWED_FORMAT, $incoming) === 1
            ? $incoming
            : (string) Str::uuid();

        $this->context->add('request_id', $requestId);

        $response = $next($request);
        $response->headers->set(self::HEADER, $requestId);

        return $response;
    }
}
