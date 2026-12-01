<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Infrastructure\Console;

use App\Modules\Waterbody\Application\WaterbodyQueries;
use Illuminate\Console\Command;
use Illuminate\Database\ConnectionInterface;
use stdClass;

/** Waterbodies to picture: id, best name, area, bounding box and a light outline, as NDJSON. */
final class ExportWaterbodyFramesCommand extends Command
{
    protected $signature = 'waterbodies:export-frames {output : NDJSON file} {--country= : ISO country code, e.g. FI} {--min-area=0 : smallest area in m²} {--limit=0}';

    protected $description = 'Export waterbody frames for tools/geodata picture preparation';

    public function handle(ConnectionInterface $db): int
    {
        $output = $this->argument('output');
        $country = $this->option('country');
        $minArea = (float) $this->option('min-area');
        $limit = (int) $this->option('limit');
        $handle = fopen($output, 'wb');
        if ($handle === false) {
            $this->components->error('Cannot write the output file.');

            return self::FAILURE;
        }
        $sql = 'SELECT w.id, COALESCE(w.name, n.name) AS name, w.area_m2, ST_XMin(w.geom) AS min_lon, ST_YMin(w.geom) AS min_lat,
                ST_XMax(w.geom) AS max_lon, ST_YMax(w.geom) AS max_lat,
                ST_AsGeoJSON(ST_Multi(ST_Simplify(w.geom, GREATEST(ST_XMax(w.geom) - ST_XMin(w.geom), ST_YMax(w.geom) - ST_YMin(w.geom)) / 300)), 5) AS outline
             FROM waterbodies w ' . WaterbodyQueries::NAMES . ' WHERE w.area_m2 >= ?' . (is_string($country) && $country !== '' ? ' AND w.country_code = ?' : '') . '
             ORDER BY w.area_m2 DESC' . ($limit > 0 ? ' LIMIT ' . $limit : '');
        $bindings = is_string($country) && $country !== '' ? [$minArea, strtoupper($country)] : [$minArea];
        $count = 0;
        foreach ($db->cursor($sql, $bindings) as $row) {
            if (! $row instanceof stdClass) {
                continue;
            }
            fwrite($handle, json_encode([
                'id' => $row->id,
                'name' => $row->name,
                'area_m2' => self::number($row->area_m2),
                'bbox' => [self::number($row->min_lon), self::number($row->min_lat), self::number($row->max_lon), self::number($row->max_lat)],
                'outline' => is_string($row->outline) ? json_decode($row->outline, true, 64, JSON_THROW_ON_ERROR) : null,
            ], JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE) . "\n");
            $count++;
        }
        fclose($handle);
        $this->components->info("{$count} frames written.");

        return self::SUCCESS;
    }

    private static function number(mixed $value): float
    {
        return is_numeric($value) ? (float) $value : 0.0;
    }
}
