<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Accounting;

use DateTimeImmutable;
use DateTimeZone;
use Illuminate\Database\ConnectionInterface;
use InvalidArgumentException;
use stdClass;

/** Aggregates independent meters and currency totals, never fabricates a cost or total token count. */
final readonly class UsageSummary
{
    public function __construct(private ConnectionInterface $db) {}

    /** @return array<string, list<array<array-key, mixed>>> */
    public function between(DateTimeImmutable $from, DateTimeImmutable $until): array
    {
        if ($from >= $until) {
            throw new InvalidArgumentException('Invalid AI usage period.');
        }
        $utc = new DateTimeZone('UTC');
        $bounds = [$from->setTimezone($utc)->format('Y-m-d H:i:s.uP'), $until->setTimezone($utc)->format('Y-m-d H:i:s.uP')];
        return [
            'requests' => self::rows($this->db->select('SELECT task_type, state, COUNT(*)::text AS requests
                FROM ai_requests WHERE created_at >= ? AND created_at < ? GROUP BY task_type, state ORDER BY task_type, state', $bounds)),
            'calls' => self::rows($this->db->select('SELECT provider, state, COUNT(*) FILTER (WHERE state <> \'not_sent\')::text AS calls,
                COUNT(*) FILTER (WHERE cost_amount IS NULL AND state <> \'not_sent\')::text AS unknown_cost_calls,
                COUNT(*) FILTER (WHERE NOT usage_reported AND state <> \'not_sent\')::text AS unknown_usage_calls
                FROM ai_provider_calls WHERE started_at >= ? AND started_at < ? GROUP BY provider, state ORDER BY provider, state', $bounds)),
            'costs' => self::rows($this->db->select('SELECT provider, cost_currency AS currency, SUM(cost_amount)::text AS reported_amount, COUNT(*)::text AS reported_calls
                FROM ai_provider_calls WHERE started_at >= ? AND started_at < ? AND cost_amount IS NOT NULL
                GROUP BY provider, cost_currency ORDER BY provider, cost_currency', $bounds)),
            'usage' => self::rows($this->db->select('SELECT c.provider, u.meter, u.unit, SUM(u.quantity)::text AS quantity, COUNT(DISTINCT c.id)::text AS calls
                FROM ai_usage u JOIN ai_provider_calls c ON c.id = u.call_id
                WHERE c.started_at >= ? AND c.started_at < ? GROUP BY c.provider, u.meter, u.unit ORDER BY c.provider, u.meter, u.unit', $bounds)),
        ];
    }

    /** @return array<string,list<array<array-key,mixed>>> */
    public function byTaskAndProvider(DateTimeImmutable $from, DateTimeImmutable $until): array
    {
        if ($from >= $until) {
            throw new InvalidArgumentException('Invalid AI usage period.');
        }
        $utc = new DateTimeZone('UTC');
        $bounds = [$from->setTimezone($utc)->format('Y-m-d H:i:s.uP'), $until->setTimezone($utc)->format('Y-m-d H:i:s.uP')];
        return [
            'calls_by_task_provider' => self::rows($this->db->select('SELECT r.task_type, c.provider, c.state, COUNT(*) FILTER (WHERE c.state <> \'not_sent\')::text AS calls,
                COUNT(*) FILTER (WHERE c.cost_amount IS NULL AND c.state <> \'not_sent\')::text AS unknown_cost_calls,
                COUNT(*) FILTER (WHERE NOT c.usage_reported AND c.state <> \'not_sent\')::text AS unknown_usage_calls
                FROM ai_provider_calls c JOIN ai_requests r ON r.id = c.request_id
                WHERE c.started_at >= ? AND c.started_at < ? GROUP BY r.task_type,c.provider,c.state ORDER BY r.task_type,c.provider,c.state', $bounds)),
            'costs_by_task_provider' => self::rows($this->db->select('SELECT r.task_type,c.provider,c.cost_currency AS currency,
                SUM(c.cost_amount)::text AS reported_amount,COUNT(*)::text AS reported_calls
                FROM ai_provider_calls c JOIN ai_requests r ON r.id = c.request_id
                WHERE c.started_at >= ? AND c.started_at < ? AND c.cost_amount IS NOT NULL
                GROUP BY r.task_type,c.provider,c.cost_currency ORDER BY r.task_type,c.provider,c.cost_currency', $bounds)),
            'usage_by_task_provider' => self::rows($this->db->select('SELECT r.task_type,c.provider,u.meter,u.unit,SUM(u.quantity)::text AS quantity,
                COUNT(DISTINCT c.id)::text AS calls FROM ai_usage u JOIN ai_provider_calls c ON c.id=u.call_id JOIN ai_requests r ON r.id=c.request_id
                WHERE c.started_at >= ? AND c.started_at < ? GROUP BY r.task_type,c.provider,u.meter,u.unit ORDER BY r.task_type,c.provider,u.meter,u.unit', $bounds)),
        ];
    }

    /**
     * @param array<mixed> $rows
     * @return list<array<array-key, mixed>>
     */
    private static function rows(array $rows): array
    {
        $items = [];
        foreach ($rows as $row) {
            if ($row instanceof stdClass) {
                $items[] = get_object_vars($row);
            }
        }
        return $items;
    }
}
