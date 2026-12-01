<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

use RuntimeException;

/** No provider call may be made with a missing or unrecognised task revision. */
final class AiConfigurationUnavailable extends RuntimeException
{
    public function __construct()
    {
        parent::__construct('AI task configuration is unavailable.');
    }
}
