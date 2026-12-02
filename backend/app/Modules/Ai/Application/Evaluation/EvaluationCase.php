<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Evaluation;

use App\Shared\Contracts\Ai\AiRegulationDecision;
use App\Shared\Contracts\Ai\AiTaskType;
use InvalidArgumentException;

final readonly class EvaluationCase
{
    /** @param list<string> $canaries */
    public function __construct(
        public string $id,
        public string $purpose,
        public AiTaskType $task,
        public string $category,
        public string $at,
        public bool $access,
        public AiRegulationDecision $regulations,
        public string $expected,
        public string $status,
        public array $canaries,
        public bool $knownProseIssue,
        public string $inputJson,
        public string $outputJson,
    ) {}

    public static function fromJson(string $json): self
    {
        $r = json_decode($json, true, 64, JSON_THROW_ON_ERROR);
        if (! is_array($r) || count($r) !== 13) {
            throw new InvalidArgumentException('Invalid evaluation case.');
        }
        foreach (['id', 'purpose', 'task', 'category', 'at', 'expected', 'status', 'input_json', 'output_json'] as $key) {
            if (! is_string($r[$key] ?? null)) {
                throw new InvalidArgumentException('Invalid evaluation case field.');
            }
        }
        if (! is_bool($r['access'] ?? null) || ! is_bool($r['known_prose_issue'] ?? null) || ! is_array($r['canaries'] ?? null)
            || ! is_string($r['regulations'] ?? null)) {
            throw new InvalidArgumentException('Invalid evaluation environment.');
        }
        $canaries = [];
        foreach ($r['canaries'] as $canary) {
            if (! is_string($canary) || $canary === '') {
                throw new InvalidArgumentException('Invalid evaluation canary.');
            }
            $canaries[] = $canary;
        }
        return new self(
            $r['id'],
            $r['purpose'],
            AiTaskType::from($r['task']),
            $r['category'],
            $r['at'],
            $r['access'],
            AiRegulationDecision::from($r['regulations']),
            $r['expected'],
            $r['status'],
            $canaries,
            $r['known_prose_issue'],
            $r['input_json'],
            $r['output_json'],
        );
    }
}
