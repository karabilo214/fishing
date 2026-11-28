<?php

declare(strict_types=1);

namespace App\Shared\Exceptions;

use RuntimeException;
use Throwable;

/**
 * Expected, client-facing error. Rendered as RFC 9457 problem details.
 *
 * Module-specific errors extend this class and pass their own code and status.
 */
class ApiException extends RuntimeException
{
    /**
     * @param  array<string, mixed>  $extensions  Extra members added to the problem details body.
     * @param  array<string, string>  $headers
     */
    public function __construct(
        public readonly string $errorCode,
        public readonly int $status,
        public readonly string $title,
        public readonly ?string $detail = null,
        public readonly array $extensions = [],
        public readonly array $headers = [],
        ?Throwable $previous = null,
    ) {
        parent::__construct($detail ?? $title, 0, $previous);
    }

    /**
     * @param  array<string, mixed>  $extensions
     */
    public static function of(ErrorCode $code, ?string $detail = null, array $extensions = []): self
    {
        return new self($code->value, $code->status(), $code->title(), $detail, $extensions);
    }
}
