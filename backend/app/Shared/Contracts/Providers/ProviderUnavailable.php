<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Providers;

use RuntimeException;
use Throwable;

/**
 * An adapter could not deliver. `retryable` marks transient failures (timeouts, 5xx) that a
 * bounded retry may fix; configuration and data errors are not retried.
 */
class ProviderUnavailable extends RuntimeException
{
    public function __construct(string $message, public readonly bool $retryable = false, ?Throwable $previous = null)
    {
        parent::__construct($message, 0, $previous);
    }
}
