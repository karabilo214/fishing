<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Http;

use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Illuminate\Auth\Access\AuthorizationException;
use Illuminate\Auth\AuthenticationException;
use Illuminate\Database\Eloquent\ModelNotFoundException;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Log\Context\Repository as ContextRepository;
use Illuminate\Validation\ValidationException;
use Symfony\Component\HttpKernel\Exception\HttpExceptionInterface;
use Throwable;

/**
 * Renders every API error as RFC 9457 problem details (application/problem+json).
 *
 * Body: type, title, status, detail, instance, plus extensions:
 *  - code       stable machine-readable error code (see ErrorCode);
 *  - request_id correlation id of the request (also in the X-Request-Id header);
 *  - errors     field => list of messages, for validation failures only.
 */
final readonly class ProblemDetailsRenderer
{
    public const string CONTENT_TYPE = 'application/problem+json';

    public function __construct(
        private ContextRepository $context,
        private bool $debug,
    ) {}

    public function __invoke(Throwable $e, Request $request): ?JsonResponse
    {
        if (! $request->is('api/*', 'admin-api/*') && ! $request->expectsJson()) {
            return null;
        }

        $problem = $this->toProblem($e);

        $body = array_filter([
            'type' => 'about:blank',
            'title' => $problem->title,
            'status' => $problem->status,
            'detail' => $problem->detail,
            'instance' => '/' . ltrim($request->path(), '/'),
            'code' => $problem->errorCode,
            'request_id' => $this->context->get('request_id'),
            ...$problem->extensions,
        ], static fn(mixed $value): bool => $value !== null);

        if ($this->debug && $problem->status >= 500) {
            $body['debug'] = [
                'exception' => $e::class,
                'message' => $e->getMessage(),
                'file' => $e->getFile() . ':' . $e->getLine(),
            ];
        }

        return new JsonResponse(
            $body,
            $problem->status,
            ['Content-Type' => self::CONTENT_TYPE, ...$problem->headers],
        );
    }

    private function toProblem(Throwable $e): ApiException
    {
        return match (true) {
            $e instanceof ApiException => $e,
            $e instanceof ValidationException => ApiException::of(
                ErrorCode::ValidationFailed,
                extensions: ['errors' => $e->errors()],
            ),
            $e instanceof AuthenticationException => ApiException::of(ErrorCode::Unauthenticated),
            $e instanceof AuthorizationException => ApiException::of(ErrorCode::Forbidden),
            // Never reveal which model or id was requested: avoids resource enumeration.
            $e instanceof ModelNotFoundException => ApiException::of(ErrorCode::NotFound),
            $e instanceof HttpExceptionInterface => $this->fromHttpException($e),
            default => ApiException::of(ErrorCode::InternalError),
        };
    }

    private function fromHttpException(HttpExceptionInterface $e): ApiException
    {
        $code = match ($e->getStatusCode()) {
            400 => ErrorCode::BadRequest,
            401 => ErrorCode::Unauthenticated,
            403 => ErrorCode::Forbidden,
            404 => ErrorCode::NotFound,
            405 => ErrorCode::MethodNotAllowed,
            409 => ErrorCode::Conflict,
            419 => ErrorCode::CsrfTokenMismatch,
            422 => ErrorCode::ValidationFailed,
            429 => ErrorCode::TooManyRequests,
            503 => ErrorCode::ServiceUnavailable,
            default => null,
        };

        /** @var array<string, string> $headers */
        $headers = $e->getHeaders();

        if ($code === null) {
            $status = $e->getStatusCode();
            $internal = $status >= 500 ? ErrorCode::InternalError : ErrorCode::BadRequest;

            return new ApiException($internal->value, $status, $internal->title(), headers: $headers);
        }

        return new ApiException($code->value, $code->status(), $code->title(), headers: $headers);
    }
}
