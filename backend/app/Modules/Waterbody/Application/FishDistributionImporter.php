<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use Illuminate\Database\ConnectionInterface;
use InvalidArgumentException;

/** Atomic replacement of a pinned geographical context dataset. */
final readonly class FishDistributionImporter
{
    public const string SOURCE = 'freshwater-basins-202412';

    public function __construct(private ConnectionInterface $db) {}

    /**
     * @param iterable<int,array<string,mixed>> $records
     * @return array{basins:int,species:int,links:int}
     */
    public function import(iterable $records, string $sha256): array
    {
        if (! preg_match('/^[a-f0-9]{64}$/D', $sha256)) {
            throw new InvalidArgumentException('SHA-256 pin required.');
        }

        return $this->db->transaction(function () use ($records, $sha256): array {
            $header = false;
            $basins = $species = $links = 0;
            $speciesBatch = $linkBatch = [];
            foreach ($records as $row) {
                if (! $header) {
                    $metadata = $row['dataset'] ?? null;
                    if (! is_array($metadata) || ($metadata['id'] ?? null) !== self::SOURCE
                        || ($metadata['licence'] ?? null) !== 'CC BY 4.0'
                        || ($metadata['scope'] ?? null) !== 'drainage_basin_context_not_waterbody_presence') {
                        throw new InvalidArgumentException('Expected pinned basin-context dataset header.');
                    }
                    $this->db->table('fish_distribution_datasets')->updateOrInsert(['id' => self::SOURCE], [
                        'provider_id' => self::SOURCE, 'metadata' => json_encode($metadata, JSON_THROW_ON_ERROR),
                        'file_sha256' => $sha256, 'imported_at' => now(),
                    ]);
                    $this->db->table('fish_distribution_basins')->where('dataset_id', self::SOURCE)->delete();
                    $this->db->table('fish_distribution_species')->where('dataset_id', self::SOURCE)->delete();
                    $header = true;
                    continue;
                }
                if (($row['kind'] ?? null) === 'basin') {
                    if ($species > 0 || ! is_array($row['geometry'] ?? null)) {
                        throw new InvalidArgumentException('Basin polygons must precede species.');
                    }
                    $this->db->insert(
                        'INSERT INTO fish_distribution_basins (dataset_id,source_id,name,realm,geom)
                        VALUES (?,?,?,?,ST_Multi(ST_CollectionExtract(ST_MakeValid(ST_SetSRID(ST_GeomFromGeoJSON(?),4326)),3)))',
                        [self::SOURCE, self::text($row, 'id'), self::text($row, 'name'), self::text($row, 'realm'), json_encode($row['geometry'], JSON_THROW_ON_ERROR)],
                    );
                    $basins++;
                } elseif (($row['kind'] ?? null) === 'species') {
                    $name = self::text($row, 'scientific_name');
                    $identity = $row['biological_species_id'] ?? null;
                    if (($identity !== null && (! is_string($identity) || ! preg_match('/^[a-f0-9-]{36}$/D', $identity)))
                        || ! is_array($row['basins'] ?? null) || $row['basins'] === []) {
                        throw new InvalidArgumentException('Species identity and basin references required.');
                    }
                    $speciesBatch[] = ['dataset_id' => self::SOURCE, 'scientific_name' => $name,
                        'biological_species_id' => $identity, 'family' => self::text($row, 'family'),
                        'source_references' => is_string($row['references'] ?? null) ? $row['references'] : ''];
                    $seen = [];
                    foreach ($row['basins'] as $basin) {
                        if (! is_string($basin) || $basin === '') {
                            throw new InvalidArgumentException('Invalid basin identifier.');
                        }
                        if (isset($seen[$basin])) {
                            continue;
                        }
                        $seen[$basin] = true;
                        $linkBatch[] = ['dataset_id' => self::SOURCE, 'basin_id' => $basin, 'scientific_name' => $name];
                        $links++;
                    }
                    $species++;
                    if (count($speciesBatch) >= 300) {
                        $this->flush($speciesBatch, $linkBatch);
                        $speciesBatch = $linkBatch = [];
                    }
                } else {
                    throw new InvalidArgumentException('Unknown distribution record.');
                }
            }
            if (! $header || $basins === 0 || $species === 0) {
                throw new InvalidArgumentException('Nonempty basins and species required.');
            }
            $this->flush($speciesBatch, $linkBatch);

            return ['basins' => $basins, 'species' => $species, 'links' => $links];
        });
    }

    /** @param array<string,mixed> $row */
    private static function text(array $row, string $key): string
    {
        if (! is_string($row[$key] ?? null) || trim($row[$key]) === '' || strlen($row[$key]) > 255) {
            throw new InvalidArgumentException('Missing or invalid ' . $key);
        }

        return $row[$key];
    }

    /**
     * @param list<array<string,mixed>> $species
     * @param list<array<string,mixed>> $links
     */
    private function flush(array $species, array $links): void
    {
        if ($species !== []) {
            $this->db->table('fish_distribution_species')->insert($species);
            foreach (array_chunk($links, 1000) as $batch) {
                $this->db->table('fish_distribution_links')->insert($batch);
            }
        }
    }
}
