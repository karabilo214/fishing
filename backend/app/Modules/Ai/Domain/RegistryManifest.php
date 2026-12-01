<?php

declare(strict_types=1);

namespace App\Modules\Ai\Domain;

use App\Shared\Contracts\Ai\AiTaskType;
use InvalidArgumentException;
use JsonException;
use stdClass;

/** No provider defaults, credentials, tariffs or executable templates in this format. */
final readonly class RegistryManifest
{
    /**
     * @param list<array{key: string, provider: string, remote_model: string, accepts_images: bool, max_output_tokens: int}> $models
     * @param list<array{task_type: string, version: string, body: string, sha256: string}> $instructions
     * @param list<array{task_type: string, version: string, model_key: string, instruction_version: string, input_contract_version: string, output_contract_version: string, max_output_tokens: int}> $tasks
     */
    private function __construct(public array $models, public array $instructions, public array $tasks) {}

    /** @throws JsonException */
    public static function fromJson(string $json): self
    {
        if (strlen($json) > 2_000_000) {
            throw new InvalidArgumentException('AI registry manifest is too large.');
        }
        $decoded = json_decode($json, false, 32, JSON_THROW_ON_ERROR);
        if (! $decoded instanceof stdClass) {
            throw new InvalidArgumentException('AI registry manifest must be an object.');
        }
        $data = get_object_vars($decoded);
        $root = new RegistryRecord($data);
        $root->keys(['schema_version', 'models', 'instructions', 'tasks']);
        if ($root->text('schema_version', 64) !== 'ai-registry/v1') {
            throw new InvalidArgumentException('Unsupported AI registry manifest version.');
        }
        $models = [];
        foreach (self::records($data['models']) as $record) {
            $record->keys(['key', 'provider', 'remote_model', 'accepts_images', 'max_output_tokens']);
            $models[] = [
                'key' => $record->key('key'), 'provider' => $record->key('provider'),
                'remote_model' => $record->key('remote_model'), 'accepts_images' => $record->boolean('accepts_images'),
                'max_output_tokens' => $record->positiveInt('max_output_tokens'),
            ];
        }
        $instructions = [];
        foreach (self::records($data['instructions']) as $record) {
            $record->keys(['task_type', 'version', 'body']);
            $body = $record->text('body', 100_000);
            $instructions[] = [
                'task_type' => self::task($record), 'version' => $record->key('version'),
                'body' => $body, 'sha256' => hash('sha256', $body),
            ];
        }
        $tasks = [];
        foreach (self::records($data['tasks']) as $record) {
            $record->keys(['task_type', 'version', 'model_key', 'instruction_version', 'input_contract_version', 'output_contract_version', 'max_output_tokens']);
            $tasks[] = [
                'task_type' => self::task($record), 'version' => $record->key('version'),
                'model_key' => $record->key('model_key'), 'instruction_version' => $record->key('instruction_version'),
                'input_contract_version' => $record->key('input_contract_version'),
                'output_contract_version' => $record->key('output_contract_version'),
                'max_output_tokens' => $record->positiveInt('max_output_tokens'),
            ];
        }
        return new self($models, $instructions, $tasks);
    }

    private static function task(RegistryRecord $record): string
    {
        $task = $record->text('task_type', 64);
        return (AiTaskType::tryFrom($task) ?? throw new InvalidArgumentException('Unknown AI task type.'))->value;
    }

    /** @return list<RegistryRecord> */
    private static function records(mixed $items): array
    {
        if (! is_array($items) || ! array_is_list($items) || count($items) > 100) {
            throw new InvalidArgumentException('AI registry collections must be bounded lists.');
        }
        $records = [];
        foreach ($items as $item) {
            if (! $item instanceof stdClass) {
                throw new InvalidArgumentException('AI registry record must be an object.');
            }
            $records[] = new RegistryRecord(get_object_vars($item));
        }
        return $records;
    }
}
