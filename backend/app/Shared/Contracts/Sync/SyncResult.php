<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Sync;

/**
 * Outcome of one pushed change. On conflict, record holds the current server state so the
 * device can resolve it explicitly (AC-024: no silent data loss).
 */
final readonly class SyncResult
{
    /**
     * @param  array<string, mixed>|null  $record  current server state of the record
     * @param  array<string, list<string>>  $errors  validation errors (rejected only)
     */
    public function __construct(
        public SyncStatus $status,
        public ?int $version = null,
        public ?array $record = null,
        public array $errors = [],
        public ?string $code = null,
    ) {}

    /**
     * @param  array<string, mixed>  $record
     */
    public static function applied(int $version, array $record): self
    {
        return new self(SyncStatus::Applied, $version, $record);
    }

    /**
     * @param  array<string, mixed>|null  $record
     */
    public static function conflict(int $version, ?array $record): self
    {
        return new self(SyncStatus::Conflict, $version, $record, code: 'sync_conflict');
    }

    /**
     * @param  array<string, list<string>>  $errors
     */
    public static function rejected(string $code, array $errors = []): self
    {
        return new self(SyncStatus::Rejected, errors: $errors, code: $code);
    }

    /**
     * @return array<string, mixed>
     */
    public function toArray(): array
    {
        return array_filter([
            'status' => $this->status->value,
            'code' => $this->code,
            'version' => $this->version,
            'record' => $this->record,
            'errors' => $this->errors === [] ? null : $this->errors,
        ], static fn(mixed $value): bool => $value !== null);
    }

    /**
     * @param  array<string, mixed>  $data
     */
    public static function fromArray(array $data): self
    {
        /** @var array<string, mixed>|null $record */
        $record = is_array($data['record'] ?? null) ? $data['record'] : null;
        /** @var array<string, list<string>> $errors */
        $errors = is_array($data['errors'] ?? null) ? $data['errors'] : [];

        return new self(
            SyncStatus::from(is_string($data['status'] ?? null) ? $data['status'] : 'rejected'),
            is_int($data['version'] ?? null) ? $data['version'] : null,
            $record,
            $errors,
            is_string($data['code'] ?? null) ? $data['code'] : null,
        );
    }
}
