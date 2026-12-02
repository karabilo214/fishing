<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Instructions;

use App\Shared\Contracts\Ai\AiConfigurationUnavailable;
use App\Shared\Contracts\Ai\AiTaskType;
use stdClass;

/** Bundled candidate source files are pinned by index, component and composed-body digests. */
final readonly class BundledInstructions
{
    public const string VERSION = 'fishtactix/v1-candidate';
    public const string INDEX_SHA256 = 'b2488975be5258a5006adc9d230bd26500fd01359f896208767dea1fd9a8bff0';

    public function __construct(private string $directory) {}

    public function read(AiTaskType $task): InstructionText
    {
        $json = $this->file('index.json', self::INDEX_SHA256);
        $index = json_decode($json, depth: 16, flags: JSON_THROW_ON_ERROR);
        if (! $index instanceof stdClass || ($index->schema_version ?? null) !== 'ai-instruction-bundle/v1'
            || ($index->version ?? null) !== self::VERSION || ! is_string($index->common_sha256 ?? null)
            || ! ($index->instructions ?? null) instanceof stdClass) {
            throw new AiConfigurationUnavailable();
        }
        $expected = array_map(static fn(AiTaskType $item): string => $item->value, AiTaskType::cases());
        $actual = array_keys(get_object_vars($index->instructions));
        sort($expected);
        sort($actual);
        if ($actual !== $expected) {
            throw new AiConfigurationUnavailable();
        }
        $entry = $index->instructions->{$task->value};
        if (! $entry instanceof stdClass || ! is_string($entry->file_sha256 ?? null) || ! is_string($entry->body_sha256 ?? null)) {
            throw new AiConfigurationUnavailable();
        }
        $common = $this->file('common.txt', $index->common_sha256);
        // The enum determines the path; manifests and callers cannot supply arbitrary filenames.
        $specific = $this->file('tasks/' . strtolower($task->value) . '.txt', $entry->file_sha256);
        $body = $common . "\n" . $specific;
        if (! hash_equals($entry->body_sha256, hash('sha256', $body)) || strlen($body) > 100_000) {
            throw new AiConfigurationUnavailable();
        }
        return new InstructionText($task, self::VERSION, $body, $entry->body_sha256);
    }

    public function registryJson(): string
    {
        $instructions = [];
        foreach (AiTaskType::cases() as $task) {
            $text = $this->read($task);
            $instructions[] = ['task_type' => $task->value, 'version' => $text->version, 'body' => $text->body];
        }
        return json_encode(['schema_version' => 'ai-registry/v1', 'models' => [], 'instructions' => $instructions, 'tasks' => []], JSON_THROW_ON_ERROR | JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES);
    }

    private function file(string $name, string $sha256): string
    {
        $path = $this->directory . '/' . $name;
        if (! is_file($path) || ! is_readable($path) || filesize($path) > 100_000) {
            throw new AiConfigurationUnavailable();
        }
        $body = file_get_contents($path, length: 100_001);
        if ($body === false || ! hash_equals($sha256, hash('sha256', $body))) {
            throw new AiConfigurationUnavailable();
        }
        return $body;
    }
}
