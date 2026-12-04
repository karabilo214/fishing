<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Application;

use App\Shared\Contracts\Recommendation\DailyFactSource;
use App\Shared\Contracts\Recommendation\DailyFactsRequest;
use App\Shared\Contracts\Recommendation\FactSection;
use App\Shared\Contracts\Recommendation\RecommendationWaterbodies;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use LogicException;

/** Facts only. Generation, ranking and caching belong to subsequent roadmap items. */
final readonly class DailyFactCollector implements \App\Shared\Contracts\Recommendation\DailyFacts
{
    /** @param iterable<DailyFactSource> $sources */
    public function __construct(private RecommendationWaterbodies $waterbodies, private iterable $sources) {}

    /** @return array<string, mixed> */
    public function collect(DailyFactsRequest $request): array
    {
        $waterbody = $this->waterbodies->find($request->waterbodyId);
        if ($waterbody === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }
        $sections = $waterbody->sections;
        foreach ($this->sources as $source) {
            foreach ($source->collect($request, $request->selectedPoint ?? $waterbody->location) as $key => $section) {
                if (array_key_exists($key, $sections)) {
                    throw new LogicException('Duplicate daily fact source.');
                }
                $sections[$key] = $section;
            }
        }
        foreach (['weather', 'astronomy', 'weather_alerts', 'profile', 'tackle', 'history', 'regulations', 'accessibility', 'hydrology', 'population', 'fishing_pressure', 'route'] as $key) {
            $sections[$key] ??= FactSection::missing('source_not_connected');
        }
        ksort($sections);
        $plain = [];
        $gaps = [];
        foreach ($sections as $key => $section) {
            $plain[$key] = $section->toArray($request->collectedAt);
            if ($section->status !== 'available' || $plain[$key]['stale']) {
                $gaps[] = $key;
            }
        }

        $result = ['schema' => 'daily-recommendation-facts/v1', 'waterbody_id' => $request->waterbodyId,
            'date' => $request->date, 'timezone' => $request->timezone,
            'period' => ['start' => $request->start->format(DATE_ATOM), 'end_exclusive' => $request->end->format(DATE_ATOM)],
            'collected_at' => $request->collectedAt->format(DATE_ATOM),
            'location_role' => $request->selectedPoint === null ? 'catalogue_waterbody_reference_not_angler_position' : 'selected_fishing_point',
            'sections' => $plain, 'gaps' => $gaps];
        if ($request->selectedPoint !== null) {
            $result['selected_point'] = ['latitude' => $request->selectedPoint->latitude, 'longitude' => $request->selectedPoint->longitude];
        }
        return $result;
    }
}
