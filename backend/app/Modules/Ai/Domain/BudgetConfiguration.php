<?php

declare(strict_types=1);

namespace App\Modules\Ai\Domain;

use App\Shared\Contracts\Ai\AiTaskType;
use InvalidArgumentException;

/** Operator amounts are decimal strings, never inferred tariffs or floating-point money. */
final class BudgetConfiguration
{
    /** @param array<string,mixed> $input
     * @return array{enabled:bool,currency:string|null,daily:string|null,monthly:string|null,disabled_tasks:list<string>,estimates:array<string,array{version:string,ceiling:string}>}
     */
    public static function validate(array $input): array
    {
        $keys = array_keys($input);
        sort($keys);
        if ($keys !== ['currency','daily','disabled_tasks','enabled','estimates','monthly'] || ! is_bool($input['enabled'])
            || ($input['currency'] !== null && (! is_string($input['currency']) || preg_match('/^[A-Z]{3}$/D', $input['currency']) !== 1))
            || ! self::amount($input['daily'], $input['enabled']) || ! self::amount($input['monthly'], $input['enabled'])
            || ($input['enabled'] && $input['currency'] === null) || ! is_array($input['disabled_tasks']) || ! array_is_list($input['disabled_tasks']) || ! is_array($input['estimates'])) {
            throw new InvalidArgumentException('Invalid AI budget configuration.');
        }
        $tasks = [];
        foreach ($input['disabled_tasks'] as $task) {
            if (! is_string($task) || AiTaskType::tryFrom($task) === null) {
                throw new InvalidArgumentException('Invalid disabled AI task.');
            }
            $tasks[] = $task;
        }
        $estimates = [];
        foreach ($input['estimates'] as $key => $estimate) {
            if (! is_array($estimate) || count($estimate) !== 2 || ! is_string($estimate['version'] ?? null)
                || preg_match('/^[a-zA-Z0-9._\/-]{1,64}$/D', $estimate['version']) !== 1
                || ! is_string($estimate['ceiling'] ?? null) || ! self::amount($estimate['ceiling'], true) || preg_match('/[1-9]/', $estimate['ceiling']) !== 1) {
                throw new InvalidArgumentException('Invalid model exposure estimate.');
            }
            $estimates[(string) $key] = ['version' => $estimate['version'], 'ceiling' => $estimate['ceiling']];
        }
        return ['enabled' => $input['enabled'], 'currency' => $input['currency'], 'daily' => $input['daily'], 'monthly' => $input['monthly'], 'disabled_tasks' => $tasks, 'estimates' => $estimates];
    }

    /** @phpstan-assert-if-true string|null $value */
    private static function amount(mixed $value, bool $required): bool
    {
        return (! $required && $value === null) || (is_string($value) && preg_match('/^(?:0|[1-9][0-9]{0,23})(?:\.[0-9]{1,24})?$/D', $value) === 1);
    }
}
