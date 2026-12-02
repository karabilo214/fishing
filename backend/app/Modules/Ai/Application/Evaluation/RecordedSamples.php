<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Evaluation;

use App\Shared\Contracts\Ai\AiTaskType;
use InvalidArgumentException;
use stdClass;

final readonly class RecordedSamples
{
    /**
     * @param list<AiTaskType> $tasks
     * @param list<RecordedSample> $samples
     */
    private function __construct(public string $label, public array $tasks, public int $repetitions, public array $samples) {}

    public static function read(string $path): self
    {
        if (str_contains($path, '://') || ! is_file($path)) {
            throw new InvalidArgumentException('Local evaluation records file required.');
        }
        $json = file_get_contents($path, length: 16 * 1024 * 1024 + 1);
        if ($json === false || strlen($json) > 16 * 1024 * 1024) {
            throw new InvalidArgumentException('Evaluation records exceed the size limit.');
        }
        return self::fromJson($json);
    }

    public static function fromJson(string $json): self
    {
        if (strlen($json) > 16 * 1024 * 1024) {
            throw new InvalidArgumentException('Evaluation records exceed the size limit.');
        }
        $r = json_decode($json, depth: 64, flags: JSON_THROW_ON_ERROR);
        if (! $r instanceof stdClass) {
            throw new InvalidArgumentException('Invalid evaluation records.');
        }
        self::keys($r, ['schema_version', 'suite_sha256', 'label', 'tasks', 'repetitions', 'samples']);
        if ($r->schema_version !== 'ai-evaluation-records/v1' || $r->suite_sha256 !== EvaluationCorpus::SHA256
            || ! is_string($r->label) || ! preg_match('/^[a-zA-Z0-9._-]{1,64}$/D', $r->label)
            || ! is_int($r->repetitions) || $r->repetitions < 1 || $r->repetitions > 20
            || ! is_array($r->tasks) || ! array_is_list($r->tasks) || $r->tasks === []
            || ! is_array($r->samples) || ! array_is_list($r->samples) || count($r->samples) > 2000) {
            throw new InvalidArgumentException('Invalid evaluation records metadata.');
        }
        $tasks = [];
        foreach ($r->tasks as $task) {
            if (! is_string($task) || AiTaskType::tryFrom($task) === null || in_array(AiTaskType::from($task), $tasks, true)) {
                throw new InvalidArgumentException('Invalid evaluation task scope.');
            }
            $tasks[] = AiTaskType::from($task);
        }
        $samples = [];
        foreach ($r->samples as $sample) {
            if (! $sample instanceof stdClass) {
                throw new InvalidArgumentException('Invalid evaluation sample.');
            }
            self::keys($sample, ['case_id', 'sample', 'task_version', 'configuration_sha256', 'input_sha256', 'disclosure_sha256', 'status', 'output_json', 'latency_ms', 'usage', 'review']);
            foreach (['case_id', 'task_version', 'configuration_sha256', 'input_sha256', 'disclosure_sha256', 'status', 'output_json'] as $field) {
                if (! is_string($sample->{$field})) {
                    throw new InvalidArgumentException('Invalid evaluation sample field.');
                }
            }
            $parsed = RecordedSample::fromRecord($sample);
            if (! is_int($sample->sample) || $sample->sample < 1 || $sample->sample > $r->repetitions
                || ! in_array($sample->status, ['complete', 'refused', 'truncated', 'transport_error'], true)
                || strlen($parsed->outputJson) > 2 * 1024 * 1024
                || ($sample->latency_ms !== null && (! is_int($sample->latency_ms) || $sample->latency_ms < 0))) {
                throw new InvalidArgumentException('Invalid evaluation sample status or metrics.');
            }
            foreach ([$parsed->configurationSha256, $parsed->inputSha256, $parsed->disclosureSha256] as $digest) {
                if (! preg_match('/^[a-f0-9]{64}$/D', $digest)) {
                    throw new InvalidArgumentException('Invalid evaluation sample digest.');
                }
            }
            $samples[] = $parsed;
        }
        return new self($r->label, $tasks, $r->repetitions, $samples);
    }

    /** @param list<string> $expected */
    public static function keys(stdClass $value, array $expected): void
    {
        $actual = array_keys(get_object_vars($value));
        sort($actual);
        sort($expected);
        if ($actual !== $expected) {
            throw new InvalidArgumentException('Invalid evaluation document fields.');
        }
    }
}
