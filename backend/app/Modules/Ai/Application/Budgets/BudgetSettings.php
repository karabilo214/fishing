<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Budgets;

use App\Modules\Ai\Domain\BudgetConfiguration;
use App\Shared\Contracts\Audit\AuditTrail;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Illuminate\Contracts\Config\Repository;
use Illuminate\Database\ConnectionInterface;
use InvalidArgumentException;
use LogicException;
use stdClass;

final readonly class BudgetSettings
{
    public function __construct(private ConnectionInterface $db, private Repository $config, private AuditTrail $audit) {}

    /** The caller holds the budget control row lock when used for reserve admission.
     * @return array<string,mixed>
     */
    public function effective(?stdClass $control = null): array
    {
        $control ??= $this->db->table('ai_budget_control')->where('id', 1)->first();
        $version = $control?->budget_version;
        if (is_int($version) && $version > 0) {
            $json = $this->db->table('ai_budget_configurations')->where('version', $version)->value('settings');
            if (! is_string($json)) {
                throw new LogicException('Missing immutable AI budget configuration.');
            }
            /** @var array<string,mixed> $settings */
            $settings = json_decode($json, true, flags: JSON_THROW_ON_ERROR);
            return BudgetConfiguration::validate($settings);
        }
        $settings = $this->config->get('ai.budget');
        if (! is_array($settings)) {
            return [];
        }
        $result = [];
        foreach ($settings as $key => $value) {
            if (! is_string($key)) {
                return [];
            }
            $result[$key] = $value;
        }
        return $result;
    }

    /** @param array<string,mixed> $input */
    public function update(int $baseVersion, array $input, string $reason): void
    {
        if ($this->db->transactionLevel() !== 0) {
            throw new LogicException('AI budget configuration requires an independent committed transaction.');
        }
        $settings = BudgetConfiguration::validate($input);
        $this->db->transaction(function () use ($baseVersion, $settings, $reason): void {
            $control = $this->db->table('ai_budget_control')->where('id', 1)->lockForUpdate()->first();
            if ($control === null || $control->budget_version !== $baseVersion) {
                throw ApiException::of(ErrorCode::Conflict);
            }
            if ($control->currency !== null && $settings['currency'] !== $control->currency) {
                throw ApiException::of(ErrorCode::Conflict);
            }
            foreach (array_keys($settings['estimates']) as $model) {
                if (! $this->db->table('ai_models')->where('key', $model)->exists()) {
                    throw new InvalidArgumentException('Exposure estimates must reference registered models.');
                }
            }
            $version = $baseVersion + 1;
            $encoded = $settings;
            $encoded['estimates'] = (object) $settings['estimates'];
            $this->db->table('ai_budget_configurations')->insert(['version' => $version, 'settings' => json_encode($encoded, JSON_THROW_ON_ERROR), 'created_at' => now('UTC')]);
            $this->db->table('ai_budget_control')->where('id', 1)->update(['budget_version' => $version, 'changed_at' => now('UTC')]);
            $this->audit->record('admin.ai.budget_configured', 'ai_budget_configuration', (string) $version, ['reason' => $reason, 'base_version' => $baseVersion]);
        });
    }
}
