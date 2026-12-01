<?php

declare(strict_types=1);

namespace App\Modules\Quota\Domain;

use App\Shared\Exceptions\ApiException;

enum QuotaErrorCode: string
{
    case Exhausted = 'quota_exhausted';
    case Conflict = 'quota_conflict';
    case InvalidState = 'quota_invalid_state';
    case OverlappingPeriod = 'quota_overlapping_period';
    case LimitBelowUsage = 'quota_limit_below_usage';

    public function exception(): ApiException
    {
        return new ApiException(
            $this->value,
            $this === self::Exhausted ? 429 : 409,
            match ($this) {
                self::Exhausted => 'Quota is unavailable or exhausted',
                self::Conflict => 'Quota request conflicts with an earlier request',
                self::InvalidState => 'Invalid quota state transition',
                self::OverlappingPeriod => 'Quota periods must not overlap',
                self::LimitBelowUsage => 'Quota limit is below reserved and consumed units',
            },
        );
    }
}
