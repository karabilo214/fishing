<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Domain\Relief;

use InvalidArgumentException;

/** Conservative topology of measured depth classes, not a smooth reconstructed bottom. */
final class ReliefTopology
{
    public const string VERSION = 'measured-relief-topology/v2';

    /** @param array<string,array{depth:DepthInterval,boundary_covered:bool}> $zones
     * @param list<array{0:string,1:string}> $adjacencies
     * @return array{transitions:list<array<string,mixed>>,extrema:list<array<string,mixed>>,class_extrema:list<array<string,mixed>>}
     */
    public function analyse(array $zones, array $adjacencies): array
    {
        ksort($zones, SORT_STRING);
        $neighbors = [];
        $pairs = [];
        foreach ($adjacencies as [$a, $b]) {
            if ($a === $b || !isset($zones[$a], $zones[$b])) {
                throw new InvalidArgumentException('Invalid relief adjacency.');
            }
            [$a, $b] = strcmp($a, $b) < 0 ? [$a, $b] : [$b, $a];
            $pairs[json_encode([$a, $b], JSON_THROW_ON_ERROR)] = [$a, $b];
            $neighbors[$a][$b] = true;
            $neighbors[$b][$a] = true;
        }
        ksort($pairs, SORT_STRING);
        $transitions = [];
        foreach ($pairs as [$a, $b]) {
            $transitions[] = ['from' => $a, 'to' => $b, ...$zones[$a]['depth']->changeTo($zones[$b]['depth'])];
        }
        $extrema = [];
        $classExtrema = [];
        foreach ($zones as $id => $zone) {
            $adjacent = array_keys($neighbors[$id] ?? []);
            if (!$zone['boundary_covered'] || $adjacent === []) {
                continue;
            }
            $deeper = $shallower = true;
            $deepClass = $shallowClass = true;
            $deeperClass = $shallowerClass = false;
            foreach ($adjacent as $other) {
                $direction = $zone['depth']->changeTo($zones[$other]['depth'])['direction'];
                $deeper = $deeper && $direction === 'shallower';
                $shallower = $shallower && $direction === 'deeper';
                $otherDepth = $zones[$other]['depth'];
                $deepClass = $deepClass && $zone['depth']->min >= $otherDepth->max;
                $shallowClass = $shallowClass && $zone['depth']->max <= $otherDepth->min;
                $deeperClass = $deeperClass || $zone['depth']->max > $otherDepth->max;
                $shallowerClass = $shallowerClass || $zone['depth']->min < $otherDepth->min;
            }
            if (!$deeper && !$shallower && (($deepClass && $deeperClass) || ($shallowClass && $shallowerClass))) {
                sort($adjacent, SORT_STRING);
                $classExtrema[] = ['zone' => (string) $id,
                    'kind' => $deepClass ? 'local_deeper_class_candidate' : 'local_shallower_class_candidate',
                    'neighbors' => $adjacent, 'basis' => 'interval_class_order', 'minimum_relief_m' => 0.0];
            }
            if ($deeper || $shallower) {
                sort($adjacent, SORT_STRING);
                $extrema[] = ['zone' => (string) $id, 'kind' => $deeper ? 'local_depression_candidate' : 'local_rise_candidate', 'neighbors' => $adjacent];
            }
        }
        return ['transitions' => $transitions, 'extrema' => $extrema, 'class_extrema' => $classExtrema];
    }
}
