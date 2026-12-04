<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Application\Personalization;

use App\Modules\FishingSessions\Application\FishingHistory;
use App\Shared\Contracts\FishingHistory\PersonalHistory;
use App\Shared\Contracts\Recommendation\DailyFactsRequest;
use DateTimeImmutable;
use Illuminate\Database\ConnectionInterface;
use LogicException;
use stdClass;

/** Bounded top-k selection over an owner-scoped encrypted journal; no provider side effects. */
final readonly class RelevantHistory implements PersonalHistory
{
    public const int LIMIT = 8;
    public const int MAX_BYTES = 32768;

    public function __construct(private ConnectionInterface $db, private FishingHistory $history, private HistoryProjection $projection) {}

    public function select(DailyFactsRequest $request, array $facts, array $tackleCategories, ?\App\Shared\Contracts\FishingHistory\HistoryContext $context = null): array
    {
        if ($request->userId === null) {
            return [];
        }
        return $this->db->transaction(function () use ($request, $facts, $tackleCategories, $context): array {
            // Fishing writes use the same owner lock. Children and session form one snapshot.
            if ($this->db->table('users')->where('id', $request->userId)->lockForUpdate()->first() === null) {
                return [];
            }
            $best = [];
            $month = (int) $request->start->format('n');
            $targetConditions = $this->conditions($facts);
            $this->db->table('fishing_sessions')->where('user_id', $request->userId)->where('deleted', false)
                ->whereNotNull('ended_at')->where('ended_at', '<=', $request->collectedAt)
                ->orderBy('id')->chunkById(100, function ($rows) use (&$best, $request, $month, $targetConditions, $tackleCategories, $context): void {
                    $children = $this->db->table('fishing_session_events')->where('user_id', $request->userId)
                        ->whereIn('session_id', $rows->pluck('id'))->orderBy('id')->get()->groupBy('session_id');
                    foreach ($rows as $row) {
                        /** @var stdClass&object{id:string} $row */
                        $session = $this->history->record($row);
                        $events = [];
                        foreach ($children->get($row->id) ?? [] as $event) {
                            $events[] = $this->history->record($event);
                        }
                        $data = $this->projection->build($session, $events, $request->waterbodyId);
                        $localMonth = is_int($data['local_month']) ? $data['local_month'] : null;
                        $season = $localMonth === null ? 7 : min(abs($localMonth - $month), 12 - abs($localMonth - $month));
                        $distances = [];
                        foreach ((array) $data['conditions'] as $key => $value) {
                            if (isset($targetConditions[$key]) && (is_int($value) || is_float($value))) {
                                $target = $targetConditions[$key];
                                $distances[] = abs($value - $target) / max(1.0, abs($value), abs($target));
                            }
                        }
                        $minute = is_int($data['local_start_minute']) ? $data['local_start_minute'] : null;
                        $timeDistance = $context?->localMinute === null ? 0 : ($minute === null ? 1440
                            : min(abs($minute - $context->localMinute), 1440 - abs($minute - $context->localMinute)));
                        $speciesDistance = $context?->scientificName === null ? 0
                            : (($context->scientificName === $data['target_species'] || in_array($context->scientificName, (array) $data['caught_species'], true)) ? 0 : 1);
                        // A daily request has no selected hour/species: do not invent either.
                        $rank = [$data['same_waterbody'] ? 0 : 1, $season, $timeDistance,
                            $distances === [] ? 1 : array_sum($distances) / count($distances),
                            -count($distances), $speciesDistance, -count(array_intersect(array_filter((array) $data['tackle_categories'], is_string(...)), $tackleCategories)),
                            -(new DateTimeImmutable(is_string($data['ended_at']) ? $data['ended_at'] : throw new LogicException('Invalid history end.')))->getTimestamp(), $row->id];
                        $best[] = ['rank' => $rank, 'id' => $row->id, 'data' => $data, 'source_ids' => ['user_supplied_fishing_history']];
                        usort($best, static fn(array $a, array $b): int => $a['rank'] <=> $b['rank']);
                        $best = array_slice($best, 0, self::LIMIT);
                    }
                });
            $result = [];
            foreach ($best as $item) {
                unset($item['rank']);
                if (strlen(json_encode([...$result, $item], JSON_THROW_ON_ERROR)) <= self::MAX_BYTES) {
                    $result[] = $item;
                }
            }
            return $result;
        });
    }

    public function matches(string $owner, string $id, ?string $waterbody, array $data): bool
    {
        return $this->db->transaction(function () use ($owner, $id, $waterbody, $data): bool {
            $this->db->table('users')->where('id', $owner)->lockForUpdate()->first();
            $row = $this->db->table('fishing_sessions')->where('user_id', $owner)->where('id', $id)->where('deleted', false)->whereNotNull('ended_at')->first();
            if ($row === null) {
                return false;
            }
            $events = array_values($this->db->table('fishing_session_events')->where('user_id', $owner)->where('session_id', $id)->orderBy('id')->get()
                ->map(fn(stdClass $event): array => $this->history->record($event))->all());
            $current = $this->projection->build($this->history->record($row), $events, $waterbody);
            // Compare by value, independent of JSON property order; nested values are scalar lists/objects.
            return self::canonical($current) === self::canonical($data);
        });
    }

    private static function canonical(mixed $value): string
    {
        $normalize = function (mixed $item) use (&$normalize): mixed {
            if ($item instanceof stdClass) {
                $item = get_object_vars($item);
            }
            if (!is_array($item)) {
                return $item;
            }
            if (!array_is_list($item)) {
                ksort($item);
            }
            return array_map($normalize, $item);
        };
        return json_encode($normalize($value), JSON_THROW_ON_ERROR);
    }

    /** @param array<string,mixed> $facts
     * @return array<string,float>
     */
    private function conditions(array $facts): array
    {
        $result = [];
        $sections = (array) ($facts['sections'] ?? []);
        $weather = (array) ($sections['weather'] ?? []);
        if (($weather['status'] ?? null) !== 'available' || ($weather['stale'] ?? false) === true) {
            return [];
        }
        $data = (array) ($weather['data'] ?? []);
        foreach (HistoryProjection::NUMBERS as $key) {
            $values = [];
            foreach ((array) ($data['hours'] ?? []) as $hour) {
                $value = ((array) $hour)[$key] ?? null;
                if ((is_int($value) || is_float($value)) && is_finite((float) $value)) {
                    $values[] = (float) $value;
                }
            }
            if ($values !== []) {
                $result[$key] = array_sum($values) / count($values);
            }
        }
        return $result;
    }
}
