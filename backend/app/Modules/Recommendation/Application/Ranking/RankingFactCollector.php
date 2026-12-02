<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Application\Ranking;

use App\Modules\Recommendation\Application\DailyFactCollector;
use App\Shared\Contracts\Recommendation\DailyFactsRequest;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Carbon\CarbonImmutable;
use LogicException;

final readonly class RankingFactCollector
{
    public function __construct(private DailyFactCollector $daily, private \App\Shared\Contracts\Tackle\OwnedTackle $tackle) {}

    /** @param list<string> $ids */
    public function collect(string $userId, array $ids, string $date, string $timezone, string $language): string
    {
        sort($ids);
        $now = CarbonImmutable::now('UTC')->toDateTimeImmutable();
        $inventory = $this->tackle->snapshot($userId);
        $sections = [];
        $gaps = [];
        $candidates = [];
        $period = null;
        foreach ($ids as $index => $id) {
            $key = 'candidate_' . ($index + 1);
            $daily = $this->daily->collect(new DailyFactsRequest($id, $date, $timezone, $now, $userId));
            $period = $daily['period'];
            $candidates[] = ['id' => $key, 'waterbody_id' => $id];
            if (! is_array($daily['sections']) || ! is_array($daily['gaps'])) {
                throw new LogicException('Invalid daily facts.');
            }
            $daily['sections']['tackle'] = $inventory->facts()->toArray($now);
            foreach ($daily['sections'] as $name => $section) {
                if (! is_string($name) || ! is_array($section) || ! is_array($section['sources'] ?? null)) {
                    throw new LogicException('Invalid ranking section.');
                }
                $sectionKey = $key . '_' . $name;
                // A provider reused across lakes/sections must not share a factual namespace.
                foreach ($section['sources'] as &$source) {
                    if (! is_array($source) || ! is_string($source['id'] ?? null)) {
                        throw new LogicException('Invalid ranking source.');
                    }
                    $source['origin_id'] = $source['id'];
                    $source['id'] = 'ranking-source-' . hash('sha256', $id . ':' . $name . ':' . $source['id']);
                }
                unset($source);
                $sections[$sectionKey] = $section;
            }
            foreach ($daily['gaps'] as $gap) {
                if (! is_string($gap)) {
                    throw new LogicException('Invalid ranking gap.');
                }
                $gaps[] = $key . '_' . $gap;
            }
        }
        ksort($sections);
        sort($gaps);
        $json = json_encode(['schema_version' => 'ai-ranking-input/v1', 'task_type' => 'WATERBODY_ANALYSIS', 'language' => $language,
            'candidates' => $candidates, 'facts' => ['schema' => 'waterbody-ranking-facts/v1', 'date' => $date, 'timezone' => $timezone,
                'period' => $period, 'collected_at' => $now->format(DATE_ATOM), 'sections' => (object) $sections, 'gaps' => $gaps],
            'relevant_history' => [], 'tackle' => array_map(static fn(array $record): array => [...$record, 'source_ids' => []], $inventory->contextRecords()), 'constraints' => [], 'photos' => []], JSON_THROW_ON_ERROR);
        if (strlen($json) > 2_000_000 || count($sections) > 1024) {
            throw ApiException::of(ErrorCode::ValidationFailed);
        }
        return $json;
    }
}
