<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Operations;

use App\Shared\Contracts\Operations\OperationStatus;
use Carbon\CarbonImmutable;
use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Concerns\HasUuids;
use Illuminate\Database\Eloquent\Model;

/**
 * @property string $id
 * @property string $user_id
 * @property string $type
 * @property OperationStatus $status
 * @property array<string, mixed> $payload
 * @property ?array<string, mixed> $result
 * @property ?array{code: string, title: string} $error
 * @property ?string $quota_request_key
 * @property ?string $quota_request_hash
 * @property int $attempts
 * @property ?CarbonImmutable $started_at
 * @property ?CarbonImmutable $finished_at
 * @property CarbonImmutable $created_at
 * @property CarbonImmutable $updated_at
 */
#[Fillable(['user_id', 'type', 'status', 'payload', 'quota_request_key', 'quota_request_hash'])]
final class Operation extends Model
{
    use HasUuids;

    /**
     * @return array<string, string>
     */
    protected function casts(): array
    {
        return [
            'status' => OperationStatus::class,
            'payload' => 'array',
            'result' => 'array',
            'error' => 'array',
            'attempts' => 'integer',
            'started_at' => 'immutable_datetime',
            'finished_at' => 'immutable_datetime',
        ];
    }
}
