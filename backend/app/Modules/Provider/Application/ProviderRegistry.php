<?php

declare(strict_types=1);

namespace App\Modules\Provider\Application;

use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Providers\ProviderDefinition;
use App\Shared\Contracts\Providers\ProviderKind;
use Illuminate\Database\ConnectionInterface;
use stdClass;
use UnexpectedValueException;

/**
 * Registry of external providers (`data_providers`, `provider_coverage`).
 *
 * Candidates for a point are the enabled providers of the kind whose coverage contains it
 * and whose licence allows commercial use (the product is a subscription). A regional
 * coverage beats a worldwide one; within that the lower priority number wins.
 */
final readonly class ProviderRegistry
{
    public function __construct(private ConnectionInterface $db) {}

    /** @return list<ProviderDefinition> */
    public function candidates(ProviderKind $kind, GeoPoint $at): array
    {
        $rows = $this->db->select(
            'SELECT p.id, p.kind, p.licence, p.attribution, p.commercial_use, p.timeout_seconds, p.max_attempts, p.daily_quota,
                MIN(COALESCE(c.priority, p.priority)) AS priority, BOOL_OR(c.area IS NOT NULL) AS regional
             FROM data_providers p
             JOIN provider_coverage c ON c.provider_id = p.id
             WHERE p.kind = ? AND p.enabled AND p.commercial_use
               AND (c.area IS NULL OR ST_Intersects(c.area, ST_SetSRID(ST_MakePoint(?, ?), 4326)))
             GROUP BY p.id
             ORDER BY regional DESC, priority, p.id',
            [$kind->value, $at->longitude, $at->latitude],
        );

        return array_values(array_map(self::definition(...), array_filter($rows, static fn(mixed $r): bool => $r instanceof stdClass)));
    }

    private static function definition(stdClass $row): ProviderDefinition
    {
        $kind = ProviderKind::tryFrom(is_string($row->kind) ? $row->kind : '') ?? throw new UnexpectedValueException('Unknown provider kind.');

        return new ProviderDefinition(
            is_string($row->id) ? $row->id : throw new UnexpectedValueException('Provider id expected.'),
            $kind,
            is_string($row->licence) ? $row->licence : '',
            is_string($row->attribution) ? $row->attribution : '',
            (bool) $row->commercial_use,
            is_numeric($row->priority) ? (int) $row->priority : 100,
            is_numeric($row->timeout_seconds) ? (float) $row->timeout_seconds : 10.0,
            is_numeric($row->max_attempts) ? (int) $row->max_attempts : 1,
            is_numeric($row->daily_quota) ? (int) $row->daily_quota : null,
        );
    }
}
