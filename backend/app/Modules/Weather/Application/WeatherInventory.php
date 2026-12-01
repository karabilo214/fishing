<?php

declare(strict_types=1);

namespace App\Modules\Weather\Application;

use App\Shared\Contracts\DataAdmin\DataInventory;
use Illuminate\Database\ConnectionInterface;
use stdClass;

/** Weather data kept by the server: official warnings and original provider values. */
final readonly class WeatherInventory implements DataInventory
{
    public function __construct(private ConnectionInterface $db) {}

    public function inventory(): array
    {
        $alerts = [];
        foreach ($this->db->select(
            'SELECT provider_id AS id, count(*) AS stored, count(*) FILTER (WHERE expires IS NULL OR expires > now()) AS active, max(fetched_at) AS fetched_at
             FROM weather_alerts GROUP BY provider_id ORDER BY provider_id',
        ) as $row) {
            if ($row instanceof stdClass) {
                $alerts[] = ['id' => self::str($row->id), 'stored' => self::int($row->stored), 'active' => self::int($row->active), 'fetched_at' => self::str($row->fetched_at)];
            }
        }
        $samples = [];
        foreach ($this->db->select(
            'SELECT provider_id AS id, count(*) AS rows, count(DISTINCT cell) AS cells, min(valid_time) AS oldest, max(created_at) AS newest, sum(rejected) AS rejected
             FROM weather_source_samples GROUP BY provider_id ORDER BY provider_id',
        ) as $row) {
            if ($row instanceof stdClass) {
                $samples[] = [
                    'id' => self::str($row->id), 'rows' => self::int($row->rows), 'cells' => self::int($row->cells),
                    'oldest' => self::str($row->oldest), 'newest' => self::str($row->newest), 'rejected' => self::int($row->rejected),
                ];
            }
        }

        return [
            [
                'section' => 'weather_alerts',
                'figures' => ['active' => array_sum(array_column($alerts, 'active'))],
                'datasets' => $alerts,
            ],
            [
                'section' => 'weather_samples',
                'figures' => ['rows' => array_sum(array_column($samples, 'rows')), 'rejected' => array_sum(array_column($samples, 'rejected'))],
                'datasets' => $samples,
            ],
        ];
    }

    private static function int(mixed $value): int
    {
        return is_numeric($value) ? (int) $value : 0;
    }

    private static function str(mixed $value): string
    {
        return is_scalar($value) ? (string) $value : '';
    }
}
