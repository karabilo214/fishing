<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Infrastructure\Console;

use Illuminate\Console\Command;
use Illuminate\Database\ConnectionInterface;
use stdClass;

/** Full waterbody geometries with their source keys, as NDJSON input for depth-grid building. */
final class ExportWaterbodyGeometriesCommand extends Command
{
    protected $signature = 'waterbodies:export-geometries {output : NDJSON file}
        {--country= : ISO country code, e.g. FI}
        {--bbox= : min_lon,min_lat,max_lon,max_lat}
        {--kind= : lake, reservoir, regulated_lake or river}
        {--min-area=0 : smallest area in m²}
        {--limit=0}';

    protected $description = 'Export waterbody geometries for tools/geodata depth-grid building (ADR-0062)';

    public function handle(ConnectionInterface $db): int
    {
        $where = ['w.area_m2 >= ?'];
        $bindings = [(float) $this->option('min-area')];
        $country = $this->option('country');
        if (is_string($country) && $country !== '') {
            $where[] = 'w.country_code = ?';
            $bindings[] = strtoupper($country);
        }
        $kind = $this->option('kind');
        if (is_string($kind) && $kind !== '') {
            if (! in_array($kind, ['lake', 'reservoir', 'regulated_lake', 'river'], true)) {
                $this->components->error('Unknown kind.');

                return self::FAILURE;
            }
            $where[] = 'w.kind = ?';
            $bindings[] = $kind;
        }
        $bbox = $this->option('bbox');
        if (is_string($bbox) && $bbox !== '') {
            $parts = array_map('trim', explode(',', $bbox));
            if (count($parts) !== 4 || array_filter($parts, static fn(string $p): bool => ! is_numeric($p)) !== []) {
                $this->components->error('bbox must be min_lon,min_lat,max_lon,max_lat.');

                return self::FAILURE;
            }
            $where[] = 'w.geom && ST_MakeEnvelope(?, ?, ?, ?, 4326)';
            array_push($bindings, ...array_map('floatval', $parts));
        }
        $limit = (int) $this->option('limit');
        $handle = fopen($this->argument('output'), 'wb');
        if ($handle === false) {
            $this->components->error('Cannot write the output file.');

            return self::FAILURE;
        }
        $sql = 'SELECT w.id, w.source, w.source_id, w.kind, ST_AsGeoJSON(w.geom, 7) AS geometry FROM waterbodies w WHERE '
            . implode(' AND ', $where) . ' ORDER BY w.area_m2 DESC, w.id' . ($limit > 0 ? ' LIMIT ' . $limit : '');
        $count = 0;
        foreach ($db->cursor($sql, $bindings) as $row) {
            if (! $row instanceof stdClass || ! is_string($row->geometry)) {
                continue;
            }
            fwrite($handle, json_encode([
                'id' => $row->id,
                'source' => $row->source,
                'source_id' => $row->source_id,
                'kind' => $row->kind,
                'geometry' => json_decode($row->geometry, true, 64, JSON_THROW_ON_ERROR),
            ], JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE) . "\n");
            $count++;
        }
        fclose($handle);
        $this->components->info("{$count} geometries written.");

        return self::SUCCESS;
    }
}
