<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application;

use App\Modules\Ai\Domain\RegistryManifest;
use App\Shared\Contracts\Ai\AiConfigurationUnavailable;
use App\Shared\Contracts\Ai\AiContractDirection;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiTaskConfiguration;
use App\Shared\Contracts\Ai\AiTaskRegistry;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\Audit\AuditTrail;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Database\Query\JoinClause;
use InvalidArgumentException;
use stdClass;

final readonly class TaskRegistry implements AiTaskRegistry
{
    public function __construct(private ConnectionInterface $db, private AuditTrail $audit, private AiJsonContracts $contracts) {}

    /** Atomic append-only import. Identical replay is allowed; a changed identity is rejected. */
    public function import(RegistryManifest $manifest, string $channel = 'console', ?string $reason = null): void
    {
        $this->db->transaction(function () use ($manifest, $channel, $reason): void {
            $auditContext = ['channel' => $channel];
            if ($reason !== null) {
                $auditContext['reason'] = $reason;
            }
            // Serialize rare operator imports, including conflicting concurrent revisions.
            $this->db->select("SELECT pg_advisory_xact_lock(hashtextextended('ai-registry-import', 0))");
            foreach ($manifest->models as $model) {
                $this->append('ai_models', ['key' => $model['key']], $model, $auditContext);
            }
            foreach ($manifest->instructions as $instruction) {
                $this->append('ai_instruction_versions', ['task_type' => $instruction['task_type'], 'version' => $instruction['version']], $instruction, $auditContext);
            }
            foreach ($manifest->tasks as $task) {
                $model = $this->db->table('ai_models')->where('key', $task['model_key'])->first();
                if (! $model instanceof stdClass || ! is_int($model->max_output_tokens) || $task['max_output_tokens'] > $model->max_output_tokens) {
                    throw new InvalidArgumentException('Task output limit exceeds the registered model capability.');
                }
                $type = AiTaskType::from($task['task_type']);
                $this->contracts->schema($type, AiContractDirection::Input, $task['input_contract_version']);
                $this->contracts->schema($type, AiContractDirection::Output, $task['output_contract_version']);
                $this->append('ai_task_versions', ['task_type' => $task['task_type'], 'version' => $task['version']], [...$task, 'model_max_output_tokens' => $model->max_output_tokens], $auditContext);
            }
        });
    }

    public function resolve(AiTaskType $task, string $version): AiTaskConfiguration
    {
        $row = $this->db->table('ai_task_versions as t')
            ->join('ai_models as m', 'm.key', '=', 't.model_key')
            ->join('ai_instruction_versions as i', function (JoinClause $join): void {
                $join->on('i.task_type', '=', 't.task_type')->on('i.version', '=', 't.instruction_version');
            })
            ->where('t.task_type', $task->value)->where('t.version', $version)
            ->select(['t.*', 'm.provider', 'm.remote_model', 'm.accepts_images', 'm.max_output_tokens as model_max_output_tokens', 'i.body', 'i.sha256'])
            ->first();
        if (! $row instanceof stdClass) {
            throw new AiConfigurationUnavailable();
        }
        // The schema and importer enforce types; decode once into the public immutable value.
        $configuration = new AiTaskConfiguration(
            $task,
            self::string($row->version),
            self::string($row->model_key),
            self::string($row->provider),
            self::string($row->remote_model),
            (bool) $row->accepts_images,
            (int) self::string($row->model_max_output_tokens),
            self::string($row->instruction_version),
            self::string($row->body),
            self::string($row->sha256),
            self::string($row->input_contract_version),
            self::string($row->output_contract_version),
            (int) self::string($row->max_output_tokens),
        );
        $this->contracts->schema($task, AiContractDirection::Input, $configuration->inputContractVersion);
        $this->contracts->schema($task, AiContractDirection::Output, $configuration->outputContractVersion);
        return $configuration;
    }

    /** @return list<array{task_type: string, version: string, model_key: string, instruction_version: string}> */
    public function revisions(): array
    {
        $items = [];
        foreach ($this->db->table('ai_task_versions')->orderBy('task_type')->orderBy('version')->get() as $row) {
            $items[] = [
                'task_type' => self::string($row->task_type), 'version' => self::string($row->version),
                'model_key' => self::string($row->model_key), 'instruction_version' => self::string($row->instruction_version),
            ];
        }
        return $items;
    }

    /** @return list<list<string>> */
    public function modelRevisions(): array
    {
        $items = [];
        foreach ($this->db->table('ai_models')->orderBy('key')->get() as $row) {
            $items[] = [self::string($row->key), self::string($row->provider), self::string($row->remote_model),
                $row->accepts_images ? 'yes' : 'no', self::string($row->max_output_tokens)];
        }
        return $items;
    }

    /** @return list<list<string>> */
    public function instructionRevisions(): array
    {
        $items = [];
        foreach ($this->db->table('ai_instruction_versions')->select(['task_type', 'version', 'sha256'])
            ->orderBy('task_type')->orderBy('version')->get() as $row) {
            $items[] = [self::string($row->task_type), self::string($row->version), self::string($row->sha256)];
        }
        return $items;
    }

    /**
     * @param array<string, string> $identity
     * @param array<string, string|int|bool> $values
     * @param array<string,string> $auditContext
     */
    private function append(string $table, array $identity, array $values, array $auditContext): void
    {
        $query = $this->db->table($table)->where($identity);
        $existing = $query->first();
        if ($existing instanceof stdClass) {
            foreach ($values as $key => $value) {
                if ($existing->{$key} !== $value) {
                    throw new InvalidArgumentException('AI registry revisions are immutable; use a new version.');
                }
            }
            return;
        }
        $this->db->table($table)->insert([...$values, 'created_at' => now()->utc()]);
        $this->audit->record('ai.registry.revision_registered', $table, context: ['identity' => $identity, ...$auditContext]);
    }

    private static function string(mixed $value): string
    {
        return is_string($value) || is_int($value) ? (string) $value : throw new AiConfigurationUnavailable();
    }
}
