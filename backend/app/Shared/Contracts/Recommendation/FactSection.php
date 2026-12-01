<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Recommendation;

use DateTimeImmutable;

/** Sourced facts, with unknowns retained. No interpretation, rank or confidence score. */
final readonly class FactSection
{
    /**
     * @param array<string, mixed>|null $data
     * @param list<array<string, mixed>> $sources
     */
    private function __construct(
        public string $status,
        public ?array $data,
        public array $sources,
        public ?string $reason,
        public ?DateTimeImmutable $expiresAt,
    ) {}

    /**
     * @param array<string, mixed> $data
     * @param list<array<string, mixed>> $sources
     */
    public static function known(array $data, array $sources, ?DateTimeImmutable $expiresAt = null, ?string $partialReason = null): self
    {
        return new self($partialReason === null ? 'available' : 'partial', $data, $sources, $partialReason, $expiresAt);
    }

    public static function missing(string $reason): self
    {
        return new self('missing', null, [], $reason, null);
    }

    /** @return array<string, mixed> */
    public function toArray(DateTimeImmutable $now): array
    {
        return ['status' => $this->status, 'data' => $this->data, 'sources' => $this->sources,
            'reason' => $this->reason, 'expires_at' => $this->expiresAt?->format(DATE_ATOM),
            'stale' => $this->expiresAt !== null && $this->expiresAt <= $now];
    }
}
