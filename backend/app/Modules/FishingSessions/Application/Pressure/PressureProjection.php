<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Application\Pressure;

use DateTimeImmutable;
use UnexpectedValueException;

/** Device-reported marks, never verified effort, stock estimates or unique fish. */
final class PressureProjection
{
    public const string VERSION = 'fishing-pressure-observation/v1';
    private const array CATEGORIES = ['rods', 'reels', 'lines', 'lures', 'hooks', 'rigs', 'other'];

    /** @param array<string,mixed> $session
     * @param list<array<string,mixed>> $events
     * @return array<string,mixed>
     */
    public function build(array $session, array $events): array
    {
        $s = (array) $session['session'];
        $input = (array) $s['input'];
        $catches = [];
        $revisions = [];
        foreach ($events as $record) {
            $e = (array) $record['event'];
            $revisions[] = [$record['id'], $record['version']];
            if ($e['type'] !== 'catch' || $e['deleted']) {
                continue;
            }
            $details = (array) ($record['catch_details'] ?? []);
            $catch = (array) ($details['input'] ?? []);
            $species = (array) ($catch['species'] ?? []);
            // A moved/unknown location must never inherit the starting waterbody.
            $place = (array) $e['place'];
            $body = ($place['source'] ?? null) === 'initial_context' && ($e['location_event_id'] ?? null) === null
                ? ($input['waterbody_id'] ?? null) : null;
            $outcomes = $catch['outcomes'] ?? null;
            $quantity = $catch['quantity'] ?? null;
            if ($outcomes === null && is_int($quantity)) {
                $outcomes = ['retained' => 0, 'released' => 0, 'unknown' => $quantity];
            }
            $categories = [];
            foreach ((array) ($details['tackle_snapshots'] ?? []) as $tackle) {
                $category = ((array) $tackle)['category'] ?? null;
                if (in_array($category, self::CATEGORIES, true)) {
                    $categories[] = $category;
                }
            }
            $categories = array_values(array_unique($categories));
            sort($categories);
            $catches[] = [
                'event_id' => $record['id'], 'event_version' => $record['version'],
                'occurred_at' => $catch['caught_at'] ?? $e['occurred_at'],
                'waterbody_id' => $body,
                // Free-text sections cannot be treated as calibrated aggregation cells.
                'section_id' => null,
                'scientific_name' => self::species($species['scientific_name'] ?? null),
                'quantity' => $quantity, 'outcomes' => $outcomes,
                'method' => $input['method'] ?? null, 'tackle_categories' => $categories,
            ];
        }
        sort($revisions);
        usort($catches, static fn(array $a, array $b): int => strcmp(self::text($a['event_id']), self::text($b['event_id'])));
        return [
            'schema_version' => self::VERSION,
            'source_revision' => hash('sha256', json_encode([self::VERSION, $session['version'], $revisions], JSON_THROW_ON_ERROR)),
            'started_at' => $s['started_at'], 'ended_at' => $s['ended_at'],
            'session_status' => $s['ended_at'] === null ? 'active' : 'completed',
            'effort_seconds' => null, 'effort_completeness' => 'unknown',
            'catch_completeness' => 'unknown', 'verified_zero_catch' => false,
            'catches' => $catches,
        ];
    }

    /** Filters accepted catch times at a calculation cutoff, never by upload time.
     * @param array<string,mixed> $projection
     * @return array<string,mixed>|null
     */
    public function at(array $projection, DateTimeImmutable $at): ?array
    {
        if (new DateTimeImmutable(self::text($projection['started_at'])) > $at) {
            return null;
        }
        if ($projection['ended_at'] !== null && new DateTimeImmutable(self::text($projection['ended_at'])) > $at) {
            $projection['ended_at'] = null;
            $projection['session_status'] = 'active';
        }
        /** @var list<array<string,mixed>> $catches */
        $catches = $projection['catches'];
        $projection['catches'] = array_values(array_filter($catches, static fn(array $catch): bool => new DateTimeImmutable(self::text($catch['occurred_at'])) <= $at));
        return $projection;
    }
    private static function species(mixed $value): ?string
    {
        return is_string($value) && preg_match('/^[A-Z][a-z]{1,40} [a-z]{1,40}$/D', $value) === 1 ? $value : null;
    }

    private static function text(mixed $value): string
    {
        if (!is_string($value)) {
            throw new UnexpectedValueException('Invalid pressure observation.');
        }
        return $value;
    }
}
