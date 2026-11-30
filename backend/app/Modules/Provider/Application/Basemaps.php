<?php

declare(strict_types=1);

namespace App\Modules\Provider\Application;

use Illuminate\Database\ConnectionInterface;
use JsonException;
use stdClass;

/**
 * Base map styles for the app, best first (ADR-0016). Only enabled providers of kind `map`
 * with worldwide coverage and a commercial licence; the app falls back down the list.
 */
final readonly class Basemaps
{
    public function __construct(private ConnectionInterface $db) {}

    /** @return list<array{id: string, style_url: string, attribution: string, offline: array{max_tiles: int|null, max_bytes: int|null, max_parallel: int|null}}> */
    public function list(): array
    {
        $rows = $this->db->select(
            "SELECT p.id, p.endpoint, p.attribution, p.settings FROM data_providers p
             WHERE p.kind = 'map' AND p.enabled AND p.commercial_use AND p.endpoint IS NOT NULL
               AND EXISTS (SELECT 1 FROM provider_coverage c WHERE c.provider_id = p.id AND c.area IS NULL)
             ORDER BY p.priority, p.id",
        );
        $maps = [];
        foreach ($rows as $row) {
            if (! $row instanceof stdClass || ! is_string($row->id) || ! is_string($row->endpoint) || ! is_string($row->attribution)) {
                continue;
            }
            try {
                $settings = is_string($row->settings) ? json_decode($row->settings, true, 8, JSON_THROW_ON_ERROR) : [];
            } catch (JsonException) {
                $settings = [];
            }
            $settings = is_array($settings) ? $settings : [];
            $maps[] = [
                'id' => $row->id,
                'style_url' => $row->endpoint,
                'attribution' => $row->attribution,
                'offline' => [
                    'max_tiles' => self::int($settings['offline_max_tiles'] ?? null),
                    'max_bytes' => self::int($settings['offline_max_bytes'] ?? null),
                    'max_parallel' => self::int($settings['offline_max_parallel'] ?? null),
                ],
            ];
        }

        return $maps;
    }

    private static function int(mixed $value): ?int
    {
        return is_int($value) && $value > 0 ? $value : null;
    }
}
