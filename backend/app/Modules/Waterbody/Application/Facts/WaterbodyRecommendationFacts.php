<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application\Facts;

use App\Modules\Waterbody\Application\WaterbodyFish;
use App\Modules\Waterbody\Application\WaterbodyQueries;
use App\Modules\Waterbody\Infrastructure\Biology\FishHabitatProfiles;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Recommendation\FactSection;
use App\Shared\Contracts\Recommendation\RecommendationWaterbodies;
use App\Shared\Contracts\Recommendation\RecommendationWaterbody;

final readonly class WaterbodyRecommendationFacts implements RecommendationWaterbodies
{
    public function __construct(private WaterbodyQueries $queries, private WaterbodyFish $fish, private FishHabitatProfiles $habitat) {}

    public function find(string $id): ?RecommendationWaterbody
    {
        $view = $this->queries->find($id);
        if ($view === null) {
            return null;
        }
        $source = [['id' => $view->source, 'record_id' => $view->sourceId]];
        $depths = $this->queries->depths($id);
        $fish = $this->fish->forWaterbody($id);

        return new RecommendationWaterbody(new GeoPoint($view->centroidLatitude, $view->centroidLongitude), [
            'waterbody' => FactSection::known(['name' => $view->name, 'name_source' => $view->nameSource,
                'country_code' => $view->countryCode, 'kind' => $view->kind, 'area_m2' => $view->areaM2], $source),
            'depths' => $depths === null ? FactSection::missing('no_depth_record') : FactSection::known([
                'mode' => $depths->mode->value, 'mean_depth_m' => $depths->meanDepthM, 'mean_depth_status' => $depths->meanDepthStatus,
                'deepest_measured_class_m' => $depths->deepestZone(),
                'spatial_zones_included' => false,
            ], [['id' => $depths->meanDepthSource], ...$depths->datasets], partialReason: $depths->mode->value === 'C' ? 'no_measured_depths' : null),
            'species' => $fish === null ? FactSection::missing('no_species_record') : FactSection::known(
                $fish,
                [['id' => 'waterbody-presence-and-basin-evidence', 'provenance' => 'per_species_evidence_and_basin_dataset']],
                partialReason: ($fish['status'] ?? null) !== 'observed' || ($fish['truncated'] ?? false) ? 'presence_incomplete' : null,
            ),
        ], $this->photoSpecies($fish));
    }

    /** @param array<string, mixed>|null $fish */
    private function photoSpecies(?array $fish): FactSection
    {
        if ($fish === null) {
            return FactSection::missing('no_species_record');
        }
        $data = ['status' => $fish['status'], 'checked_at' => $fish['checked_at'], 'species' => [], 'basin_species' => []];
        $sources = [['id' => 'waterbody-presence-and-basin-evidence']];
        $truncated = (bool) ($fish['truncated'] ?? false);
        $hasHabitat = false;
        foreach (['species', 'basin_species'] as $key) {
            $entries = $fish[$key] ?? [];
            if (! is_array($entries)) {
                continue;
            }
            $truncated = $truncated || count($entries) > 12;
            foreach (array_slice($entries, 0, 12) as $entry) {
                if (! is_array($entry) || ! is_string($entry['scientific_name'] ?? null)) {
                    continue;
                }
                $name = $entry['scientific_name'];
                $item = ['scientific_name' => $name];
                if ($key === 'basin_species' && isset($entry['presence_scope'])) {
                    $item['presence_scope'] = $entry['presence_scope'];
                }
                $habitat = $this->habitat->summarize($name);
                if ($habitat !== []) {
                    $item['habitat'] = $habitat;
                    $hasHabitat = true;
                }
                $data[$key][] = $item;
            }
        }
        if ($data['species'] === [] && $data['basin_species'] === []) {
            return FactSection::missing('no_species_record');
        }
        if ($hasHabitat) {
            $sources[] = ['id' => FishHabitatProfiles::SOURCE];
        }
        $data['truncated'] = $truncated;

        return FactSection::known(
            $data,
            $sources,
            partialReason: $fish['status'] !== 'observed' || $truncated ? 'presence_incomplete' : null,
        );
    }
}
