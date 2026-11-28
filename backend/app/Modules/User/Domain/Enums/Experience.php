<?php

declare(strict_types=1);

namespace App\Modules\User\Domain\Enums;

/**
 * Self-assessed angling experience (decision of 28.11.2026).
 */
enum Experience: string
{
    case Beginner = 'beginner';
    case Amateur = 'amateur';
    case Experienced = 'experienced';
    case Professional = 'professional';
}
