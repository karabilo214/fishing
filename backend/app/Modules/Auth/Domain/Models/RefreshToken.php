<?php

declare(strict_types=1);

namespace App\Modules\Auth\Domain\Models;

use Carbon\CarbonImmutable;
use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Concerns\HasUuids;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/**
 * Rotating refresh token: single use, only its SHA-256 hash is stored.
 *
 * @property string $id
 * @property string $device_id
 * @property string $token_hash
 * @property CarbonImmutable $expires_at
 * @property ?CarbonImmutable $used_at
 * @property CarbonImmutable $created_at
 * @property-read Device $device
 */
#[Fillable(['token_hash', 'expires_at'])]
final class RefreshToken extends Model
{
    use HasUuids;

    public const ?string UPDATED_AT = null;

    /**
     * @return BelongsTo<Device, $this>
     */
    public function device(): BelongsTo
    {
        return $this->belongsTo(Device::class);
    }

    /**
     * @return array<string, string>
     */
    protected function casts(): array
    {
        return [
            'expires_at' => 'immutable_datetime',
            'used_at' => 'immutable_datetime',
        ];
    }
}
