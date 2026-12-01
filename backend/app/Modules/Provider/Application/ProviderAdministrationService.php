<?php

declare(strict_types=1);

namespace App\Modules\Provider\Application;

use App\Shared\Contracts\DataAdmin\ProviderAdministration;
use App\Shared\Contracts\DataAdmin\ProviderStatus;
use Carbon\CarbonImmutable;
use Illuminate\Database\ConnectionInterface;
use stdClass;

/** Admin view of the registry: terms, coverage, use from the journal, circuit state. */
final readonly class ProviderAdministrationService implements ProviderAdministration
{
    public function __construct(private ConnectionInterface $db, private CircuitBreaker $circuit) {}

    public function providers(): array
    {
        $rows = $this->db->select(
            'SELECT id, kind, name, licence, attribution, commercial_use, terms_url, cost_model, cost_note, enabled,
                    priority, daily_quota, endpoint
             FROM data_providers ORDER BY kind, priority, id',
        );
        $today = CarbonImmutable::now('UTC')->toDateString();
        $weekStart = CarbonImmutable::now('UTC')->subDays(6)->toDateString();
        $usage = [];
        foreach ($this->db->select(
            'SELECT provider_id, SUM(requests) FILTER (WHERE day = ?) AS r_today, SUM(failures) FILTER (WHERE day = ?) AS f_today,
                    SUM(skipped) FILTER (WHERE day = ?) AS s_today, SUM(requests) AS r_week, SUM(failures) AS f_week, SUM(skipped) AS s_week
             FROM provider_usage WHERE day >= ? GROUP BY provider_id',
            [$today, $today, $today, $weekStart],
        ) as $u) {
            if ($u instanceof stdClass && is_string($u->provider_id)) {
                $usage[$u->provider_id] = $u;
            }
        }
        $coverage = [];
        foreach ($this->db->select(
            'SELECT provider_id, country_code, area IS NOT NULL AS regional, quality, data_date FROM provider_coverage ORDER BY provider_id, country_code NULLS FIRST, id',
        ) as $c) {
            if ($c instanceof stdClass && is_string($c->provider_id)) {
                $coverage[$c->provider_id][] = [
                    'country_code' => is_string($c->country_code) ? trim($c->country_code) : null,
                    'regional' => (bool) $c->regional,
                    'quality' => is_string($c->quality) ? $c->quality : null,
                    'data_date' => is_string($c->data_date) ? $c->data_date : null,
                ];
            }
        }
        $out = [];
        foreach ($rows as $row) {
            if ($row instanceof stdClass) {
                $out[] = $this->status($row, $usage[self::str($row->id)] ?? null, $coverage[self::str($row->id)] ?? []);
            }
        }

        return $out;
    }

    public function setEnabled(string $id, bool $enabled): ?ProviderStatus
    {
        $changed = $this->db->table('data_providers')->where('id', $id)->update(['enabled' => $enabled, 'updated_at' => now()]);
        if ($changed === 0) {
            return null;
        }
        foreach ($this->providers() as $provider) {
            if ($provider->id === $id) {
                return $provider;
            }
        }

        return null;
    }

    /** @param list<array{country_code: string|null, regional: bool, quality: string|null, data_date: string|null}> $coverage */
    private function status(stdClass $row, ?stdClass $usage, array $coverage): ProviderStatus
    {
        $int = static fn(mixed $v): int => is_numeric($v) ? (int) $v : 0;
        $text = static fn(mixed $v): ?string => is_string($v) && $v !== '' ? $v : null;
        $id = self::str($row->id);

        return new ProviderStatus(
            $id,
            self::str($row->kind),
            self::str($row->name),
            self::str($row->licence),
            self::str($row->attribution),
            (bool) $row->commercial_use,
            $text($row->terms_url),
            self::str($row->cost_model),
            $text($row->cost_note),
            (bool) $row->enabled,
            $int($row->priority),
            is_numeric($row->daily_quota) ? (int) $row->daily_quota : null,
            $text($row->endpoint),
            $coverage,
            ['requests' => $int($usage?->r_today), 'failures' => $int($usage?->f_today), 'skipped' => $int($usage?->s_today)],
            ['requests' => $int($usage?->r_week), 'failures' => $int($usage?->f_week), 'skipped' => $int($usage?->s_week)],
            $this->circuit->isOpen($id),
        );
    }

    private static function str(mixed $value): string
    {
        return is_scalar($value) ? (string) $value : '';
    }
}
