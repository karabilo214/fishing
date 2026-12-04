<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Domain\Relief;

use UnexpectedValueException;

/** Source-derived GeoJSON with stable logical IDs and a content revision. No casting zones. */
final class ReliefArtifact
{
    public const string VERSION = 'measured-relief-artifact/v2';
    public const string SCOPED_VERSION = 'measured-relief-artifact/v3';

    public static function edgeKey(string $a, string $b): string
    {
        $pair = strcmp($a, $b) < 0 ? [$a, $b] : [$b, $a];
        return json_encode($pair, JSON_THROW_ON_ERROR);
    }

    /** @param array<string,mixed> $report
     * @param array<string,array<string,mixed>> $zoneGeometry
     * @param array<string,array<string,mixed>> $boundaryGeometry
     * @return array<string,mixed>
     */
    public function build(array $report, array $zoneGeometry = [], array $boundaryGeometry = []): array
    {
        /** @var list<array<string,mixed>> $zones */
        $zones = $report['zones'] ?? [];
        /** @var list<array{from:string,to:string,min_m:float,max_m:float,direction:string}> $transitions */
        $transitions = $report['transitions'];
        /** @var list<array{zone:string,kind:string,neighbors:list<string>}> $extrema */
        $extrema = $report['extrema'];
        /** @var list<array{zone:string,kind:string,neighbors:list<string>,basis:string,minimum_relief_m:float}> $classExtrema */
        $classExtrema = $report['class_extrema'] ?? [];
        $evidence = [];
        foreach ($zones as $zone) {
            if (!is_string($zone['id'] ?? null)) {
                throw new UnexpectedValueException('Relief source ID missing.');
            }
            $evidence[$zone['id']] = $zone;
        }
        $features = [];
        foreach ($transitions as $transition) {
            $a = $transition['from'];
            $b = $transition['to'];
            if (!isset($evidence[$a], $evidence[$b])) {
                throw new UnexpectedValueException('Relief evidence missing.');
            }
            $geometry = $boundaryGeometry[self::edgeKey($a, $b)] ?? null;
            $this->requireGeometry($geometry, ['LineString', 'MultiLineString']);
            $features[] = $this->feature($report, 'depth_class_boundary', [$a, $b], $geometry, [
                ...$transition, 'lake_ref' => $evidence[$a]['lake_ref'], 'survey_ref' => $evidence[$a]['survey_ref'],
            ]);
        }
        foreach ([...$extrema, ...$classExtrema] as $extremum) {
            $id = $extremum['zone'];
            if (!isset($evidence[$id])) {
                throw new UnexpectedValueException('Relief evidence missing.');
            }
            $geometry = $zoneGeometry[$id] ?? null;
            $this->requireGeometry($geometry, ['MultiPolygon']);
            $features[] = $this->feature($report, $extremum['kind'], [$id], $geometry, [...$extremum, 'depth_interval' => $evidence[$id]]);
        }
        usort($features, static fn(array $a, array $b): int => strcmp($a['id'], $b['id']));
        $report['schema_version'] = isset($report['scope']) ? self::SCOPED_VERSION : self::VERSION;
        $report['feature_collection'] = ['type' => 'FeatureCollection', 'features' => $features];
        $report['revision'] = self::revision($report);
        return $report;
    }

    /** @param array<string,mixed> $report
     * @param list<string> $references
     * @param array<string,mixed> $geometry
     * @param array<string,mixed> $properties
     * @return array{type:string,id:string,geometry:array<string,mixed>,properties:array<string,mixed>}
     */
    private function feature(array $report, string $kind, array $references, array $geometry, array $properties): array
    {
        $provenance = [];
        foreach (['waterbody_id', 'dataset_id', 'source_sha256', 'data_date', 'vertical_reference', 'licence', 'attribution', 'quality', 'scale', 'topology_version', 'not_for_navigation', 'water_level_adjustment'] as $key) {
            $provenance[$key] = $report[$key] ?? null;
        }
        if (isset($report['scope'])) {
            $provenance['scope'] = $report['scope'];
        }
        $id = hash('sha256', json_encode([$report['waterbody_id'], $report['dataset_id'], $kind, $references], JSON_THROW_ON_ERROR));
        return ['type' => 'Feature', 'id' => $id, 'geometry' => $geometry, 'properties' => ['kind' => $kind, ...$properties, 'provenance' => $provenance]];
    }

    /** @param array<string,mixed>|null $geometry
     * @param list<string> $types
     * @phpstan-assert array<string,mixed> $geometry
     */
    private function requireGeometry(?array $geometry, array $types): void
    {
        if ($geometry === null || !in_array($geometry['type'] ?? null, $types, true) || !is_array($geometry['coordinates'] ?? null) || $geometry['coordinates'] === []) {
            throw new UnexpectedValueException('Relief geometry missing or incompatible.');
        }
    }

    /** @param array<string,mixed> $report */
    public static function revision(array $report): string
    {
        unset($report['revision']);
        return hash('sha256', json_encode(self::canonical($report), JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION));
    }

    private static function canonical(mixed $value): mixed
    {
        if (!is_array($value)) {
            return $value;
        }
        if (!array_is_list($value)) {
            ksort($value, SORT_STRING);
        }
        return array_map(self::canonical(...), $value);
    }
}
