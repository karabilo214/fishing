<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Evaluation;

use InvalidArgumentException;
use stdClass;

final readonly class RecordedSample
{
    public function __construct(
        public string $caseId,
        public int $sample,
        public string $taskVersion,
        public string $configurationSha256,
        public string $inputSha256,
        public string $disclosureSha256,
        public string $status,
        public string $outputJson,
        public ?int $latencyMs,
        public mixed $usage,
        public mixed $review,
    ) {}

    public static function fromRecord(stdClass $r): self
    {
        if (! is_int($r->sample) || ($r->latency_ms !== null && ! is_int($r->latency_ms))) {
            throw new InvalidArgumentException('Invalid recorded sample numbers.');
        }
        return new self(
            self::text($r->case_id),
            $r->sample,
            self::text($r->task_version),
            self::text($r->configuration_sha256),
            self::text($r->input_sha256),
            self::text($r->disclosure_sha256),
            self::text($r->status),
            self::text($r->output_json),
            $r->latency_ms,
            $r->usage,
            $r->review,
        );
    }

    private static function text(mixed $value): string
    {
        if (! is_string($value)) {
            throw new InvalidArgumentException('Invalid recorded sample text.');
        }
        return $value;
    }
}
