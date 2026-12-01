<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application\Facts;

use App\Modules\Waterbody\Application\WaterbodyFish;
use App\Modules\Waterbody\Application\WaterbodyQueries;
use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Recommendation\FactSection;
use App\Shared\Contracts\Recommendation\RecommendationWaterbodies;
use App\Shared\Contracts\Recommendation\RecommendationWaterbody;

final readonly class WaterbodyRecommendationFacts implements RecommendationWaterbodies
{
    public function __construct(private WaterbodyQueries $queries, private WaterbodyFish $fish) {}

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
        ]);
    }
}
