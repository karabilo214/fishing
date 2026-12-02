<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Admin;

use App\Modules\Ai\Application\Accounting\UsageSummary;
use App\Modules\Ai\Application\Budgets\BudgetSettings;
use App\Modules\Ai\Application\Budgets\SpendingBudget;
use App\Modules\Ai\Application\Generation\ModelAdapters;
use App\Modules\Ai\Application\TaskRegistry;
use App\Modules\Ai\Domain\RegistryManifest;
use App\Modules\Ai\Infrastructure\JsonSchema\ContractSchemas;
use App\Shared\Contracts\Ai\AiConfigurationUnavailable;
use App\Shared\Contracts\Ai\AiContractDirection;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\AiAdmin\AiAdministration;
use App\Shared\Contracts\AiAdmin\AiAdminRecord;
use App\Shared\Contracts\AiAdmin\AiAdminRegistration;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Carbon\CarbonImmutable;
use DateTimeImmutable;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Database\QueryException;
use InvalidArgumentException;
use JsonException;
use stdClass;

final readonly class Administration implements AiAdministration
{
    private const array TABLES = ['models' => 'ai_models', 'instructions' => 'ai_instruction_versions', 'task-configurations' => 'ai_task_versions'];

    public function __construct(
        private ConnectionInterface $db,
        private TaskRegistry $registry,
        private BudgetSettings $settings,
        private SpendingBudget $spending,
        private UsageSummary $summary,
        private ContractSchemas $schemas,
        private ModelAdapters $adapters,
    ) {}

    public function metadata(): AiAdminRecord
    {
        $contracts = [];
        foreach (AiTaskType::cases() as $task) {
            $contracts[] = ['task_type' => $task->value, 'input_versions' => $this->schemas->versions($task, AiContractDirection::Input), 'output_versions' => $this->schemas->versions($task, AiContractDirection::Output)];
        }
        return new AiAdminRecord(['task_types' => array_map(static fn(AiTaskType $task): string => $task->value, AiTaskType::cases()), 'providers' => $this->adapters->statuses(), 'contracts' => $contracts,
            'runtime' => ['generation_activation_editable' => false, 'evaluations_available' => false, 'provider_activation_editable' => false]]);
    }

    public function records(string $kind): array
    {
        $table = self::TABLES[$kind] ?? throw ApiException::of(ErrorCode::NotFound);
        $query = $this->db->table($table);
        $query = $kind === 'models' ? $query->orderBy('key') : $query->orderBy('task_type')->orderBy('version');
        return array_values($query->get()->map(fn(stdClass $row): AiAdminRecord => $this->present($kind, $row))->all());
    }

    public function instruction(AiTaskType $task, string $version): AiAdminRecord
    {
        $row = $this->db->table('ai_instruction_versions')->where('task_type', $task->value)->where('version', $version)->first();
        if ($row === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }
        return new AiAdminRecord([...$this->present('instructions', $row)->data, 'body' => self::text($row->body)]);
    }

    public function register(string $kind, array $record, string $reason): AiAdminRegistration
    {
        $table = self::TABLES[$kind] ?? throw ApiException::of(ErrorCode::NotFound);
        $field = $kind === 'task-configurations' ? 'tasks' : $kind;
        try {
            $payload = ['schema_version' => 'ai-registry/v1', 'models' => [], 'instructions' => [], 'tasks' => []];
            $payload[$field] = [$record];
            $manifest = RegistryManifest::fromJson(json_encode($payload, JSON_THROW_ON_ERROR));
            return $this->db->transaction(function () use ($manifest, $kind, $table, $record, $reason): AiAdminRegistration {
                $this->db->select("SELECT pg_advisory_xact_lock(hashtextextended('ai-registry-import', 0))");
                $identity = $kind === 'models' ? ['key' => $record['key']] : ['task_type' => $record['task_type'], 'version' => $record['version']];
                $existing = $this->db->table($table)->where($identity)->first();
                if ($existing !== null) {
                    $values = $kind === 'models' ? $manifest->models[0] : ($kind === 'instructions' ? $manifest->instructions[0] : $manifest->tasks[0]);
                    foreach ($values as $key => $value) {
                        if ($existing->{$key} !== $value) {
                            throw ApiException::of(ErrorCode::Conflict);
                        }
                    }
                }
                $this->registry->import($manifest, 'admin', $reason);
                $row = $this->db->table($table)->where($identity)->first();
                if ($row === null) {
                    throw ApiException::of(ErrorCode::InternalError);
                }
                $result = $kind === 'instructions' ? $this->instruction(AiTaskType::from(self::text($row->task_type)), self::text($row->version)) : $this->present($kind, $row);
                return new AiAdminRegistration($result, $existing === null);
            });
        } catch (QueryException $error) {
            $state = $error->errorInfo[0] ?? $error->getCode();
            if (in_array($state, ['23503', '23514', '23502', '22001'], true)) {
                throw self::invalid();
            }
            // QueryException may include instruction SQL bindings. Never retain its cause.
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        } catch (InvalidArgumentException|JsonException|AiConfigurationUnavailable) {
            throw self::invalid();
        }
    }

    public function budget(): AiAdminRecord
    {
        return $this->db->transaction(function (): AiAdminRecord {
            $control = $this->db->table('ai_budget_control')->where('id', 1)->lockForUpdate()->first();
            if ($control === null) {
                throw ApiException::of(ErrorCode::ServiceUnavailable);
            }
            $settings = $this->settings->effective($control);
            $settings = array_intersect_key($settings, array_flip(['enabled', 'currency', 'daily', 'monthly', 'disabled_tasks', 'estimates']));
            $settings['estimates'] = (object) (is_array($settings['estimates'] ?? null) ? $settings['estimates'] : []);
            $status = $this->spending->status();
            $status['control'] = ['stopped' => (bool) $control->stopped, 'reason' => $control->reason, 'currency' => $control->currency,
                'changed_at' => self::utc($control->changed_at), 'version' => $control->control_version];
            if (isset($status['unresolved'])) {
                $status['unresolved'] = self::text($status['unresolved']);
            }
            $version = $control->budget_version;
            return new AiAdminRecord(['version' => $version, 'source' => $version === 0 ? 'config' : 'database', 'settings' => $settings, 'status' => $status]);
        });
    }

    public function configureBudget(int $baseVersion, array $settings, string $reason): AiAdminRecord
    {
        try {
            $this->settings->update($baseVersion, $settings, $reason);
        } catch (InvalidArgumentException) {
            throw self::invalid();
        }
        return $this->budget();
    }

    public function controlBudget(bool $stopped, int $baseControlVersion, string $reason): AiAdminRecord
    {
        $this->spending->stop($stopped, $baseControlVersion, $reason);
        return $this->budget();
    }

    public function usage(DateTimeImmutable $from, DateTimeImmutable $until): AiAdminRecord
    {
        return new AiAdminRecord(['from' => $from->format('Y-m-d'), 'until' => $until->format('Y-m-d'), ...$this->summary->between($from, $until), ...$this->summary->byTaskAndProvider($from, $until)]);
    }

    private function present(string $kind, stdClass $row): AiAdminRecord
    {
        $data = $kind === 'models' ? ['key' => self::text($row->key), 'provider' => self::text($row->provider), 'remote_model' => self::text($row->remote_model), 'accepts_images' => (bool) $row->accepts_images, 'max_output_tokens' => (int) self::text($row->max_output_tokens)]
            : ['task_type' => self::text($row->task_type), 'version' => self::text($row->version)];
        if ($kind === 'instructions') {
            $data['sha256'] = self::text($row->sha256);
        }
        if ($kind === 'task-configurations') {
            foreach (['model_key', 'instruction_version', 'input_contract_version', 'output_contract_version'] as $key) {
                $data[$key] = self::text($row->{$key});
            }
            $data['max_output_tokens'] = (int) self::text($row->max_output_tokens);
        }
        return new AiAdminRecord([...$data, 'created_at' => self::utc($row->created_at)]);
    }

    private static function text(mixed $value): string
    {
        return is_string($value) || is_int($value) ? (string) $value : throw ApiException::of(ErrorCode::InternalError);
    }

    private static function utc(mixed $value): string
    {
        return CarbonImmutable::parse(self::text($value))->utc()->format('Y-m-d\TH:i:s.u\Z');
    }

    private static function invalid(): ApiException
    {
        return ApiException::of(ErrorCode::ValidationFailed, extensions: ['errors' => ['configuration' => ['AI configuration was rejected. Check fields, immutable identities and references.']]]);
    }
}
