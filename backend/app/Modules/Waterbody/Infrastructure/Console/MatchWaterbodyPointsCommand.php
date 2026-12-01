<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Infrastructure\Console;

use App\Modules\Waterbody\Application\WaterbodyQueries;
use Illuminate\Console\Command;
use Illuminate\Database\ConnectionInterface;
use stdClass;

/**
 * Finds the waterbody of each point of an NDJSON file (e.g. Wikidata lakes with a photo):
 * the waterbody containing it, else the nearest within 300 m with the same name. Lines that
 * match nothing are dropped; a waterbody matched twice keeps the first line.
 */
final class MatchWaterbodyPointsCommand extends Command
{
    protected $signature = 'waterbodies:match-points {input : NDJSON with latitude, longitude and label} {output : NDJSON with waterbody_id added}';

    protected $description = 'Attach waterbody ids to points from an open dataset';

    private const float NEAR_M = 300.0;

    public function handle(ConnectionInterface $db): int
    {
        $input = $this->argument('input');
        if (str_contains($input, '://') || ! is_file($input)) {
            $this->components->error('Readable local input required.');

            return self::FAILURE;
        }
        $out = fopen($this->argument('output'), 'wb');
        if ($out === false) {
            $this->components->error('Cannot write the output file.');

            return self::FAILURE;
        }
        $seen = [];
        $matched = 0;
        $total = 0;
        foreach (NdjsonLines::objects($input) as $line) {
            $total++;
            $lat = $line['latitude'] ?? null;
            $lon = $line['longitude'] ?? null;
            if (! is_numeric($lat) || ! is_numeric($lon)) {
                continue;
            }
            $label = is_string($line['label'] ?? null) ? $line['label'] : '';
            $row = $db->selectOne(
                'SELECT w.id FROM waterbodies w ' . WaterbodyQueries::NAMES . '
                 WHERE w.geom && ST_Expand(ST_SetSRID(ST_MakePoint(?, ?), 4326), 0.01)
                   AND (ST_Intersects(w.geom, ST_SetSRID(ST_MakePoint(?, ?), 4326))
                    OR (ST_DWithin(w.geom::geography, ST_SetSRID(ST_MakePoint(?, ?), 4326)::geography, ?)
                        AND lower(COALESCE(w.name, n.name)) = lower(?)))
                 ORDER BY ST_Intersects(w.geom, ST_SetSRID(ST_MakePoint(?, ?), 4326)) DESC,
                          ST_Distance(w.geom::geography, ST_SetSRID(ST_MakePoint(?, ?), 4326)::geography)
                 LIMIT 1',
                [$lon, $lat, $lon, $lat, $lon, $lat, self::NEAR_M, $label, $lon, $lat, $lon, $lat],
            );
            if (! $row instanceof stdClass || ! is_string($row->id) || isset($seen[$row->id])) {
                continue;
            }
            $seen[$row->id] = true;
            fwrite($out, json_encode(['waterbody_id' => $row->id] + $line, JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE) . "\n");
            $matched++;
        }
        fclose($out);
        $this->components->info("{$matched} of {$total} points matched a waterbody.");

        return self::SUCCESS;
    }
}
