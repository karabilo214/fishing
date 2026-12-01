<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

use RuntimeException;

/** Expected transport/configuration failure. Never wrap SDK messages or raw response bodies. */
final class AiCallFailure extends RuntimeException
{
    public function __construct()
    {
        parent::__construct('AI model call failed.');
    }
}
