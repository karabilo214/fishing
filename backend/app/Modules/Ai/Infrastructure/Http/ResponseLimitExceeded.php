<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Http;

use RuntimeException;

/** Fixed message only; never wrap request options, response bodies or credentials. */
final class ResponseLimitExceeded extends RuntimeException
{
    public function __construct()
    {
        parent::__construct('AI response transport limit exceeded.');
    }
}
