<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Evaluation;

use InvalidArgumentException;

final readonly class EvaluationCorpus
{
    public const string VERSION = 'ai-evaluation/v1';
    public const string SHA256 = 'c152bb8f08fd4b7206bb3fd87c63e923add25cd7f9a3f7ab2c58f384d2fd99da';

    public function __construct(private string $path) {}

    /** @return array<string, EvaluationCase> */
    public function cases(): array
    {
        $jsonl = file_get_contents($this->path);
        if ($jsonl === false || ! hash_equals(self::SHA256, hash('sha256', $jsonl))) {
            throw new InvalidArgumentException('Evaluation corpus integrity check failed.');
        }
        $cases = [];
        foreach (explode("\n", trim($jsonl)) as $line) {
            $case = EvaluationCase::fromJson($line);
            if (isset($cases[$case->id])) {
                throw new InvalidArgumentException('Duplicate evaluation case.');
            }
            $cases[$case->id] = $case;
        }
        return $cases;
    }
}
