<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Application\Personalization;

use App\Shared\Contracts\Recommendation\IanaTimezone;
use DateTimeImmutable;
use UnexpectedValueException;

/** Positive selection from device-reported history. Never promotes cached forecasts to observations. */
final class HistoryProjection
{
    public const string VERSION = 'personal-history/v1';
    public const array NUMBERS = ['air_temperature_k', 'sea_level_pressure_pa', 'wind_speed_m_s'];
    public const array CATEGORIES = ['rods', 'reels', 'lines', 'lures', 'hooks', 'rigs', 'other'];
    public const array METHODS = ['spinning', 'float', 'feeder', 'fly', 'carp', 'trolling', 'ice', 'sea'];

    /** @param array<string,mixed> $session
     * @param list<array<string,mixed>> $events
     * @return array<string,mixed>
     */
    public function build(array $session, array $events, ?string $waterbody): array
    {
        $s = (array) $session['session'];
        $input = (array) $s['input'];
        $start = new DateTimeImmutable(self::text($s['started_at']));
        $end = new DateTimeImmutable(self::text($s['ended_at']));
        $zone = is_string($input['timezone'] ?? null) ? IanaTimezone::resolve($input['timezone']) : null;
        $local = $zone === null ? null : $start->setTimezone($zone);
        $species = [];
        $target = (array) ($input['target_species'] ?? []);
        $targetName = self::species($target['scientific_name'] ?? null);
        $categories = [];
        $count = 0;
        $quantity = 0;
        $unknown = 0;
        $hasPhoto = false;
        $revisions = [];
        foreach ($events as $record) {
            $event = (array) $record['event'];
            $revisions[] = [$record['id'], $record['version']];
            if ($event['deleted'] || $event['type'] !== 'catch') {
                continue;
            }
            $count++;
            $details = (array) ($record['catch_details'] ?? []);
            $catch = (array) ($details['input'] ?? []);
            $n = $catch['quantity'] ?? null;
            if (is_int($n) && $n > 0) {
                $quantity += $n;
            } else {
                $unknown++;
            }
            $hasPhoto = $hasPhoto || ($catch['photo_ids'] ?? []) !== [];
            $name = self::species(((array) ($catch['species'] ?? []))['scientific_name'] ?? null);
            if ($name !== null) {
                $species[] = $name;
            }
            foreach ((array) ($details['tackle_snapshots'] ?? []) as $tackle) {
                $category = ((array) $tackle)['category'] ?? null;
                if (in_array($category, self::CATEGORIES, true)) {
                    $categories[] = $category;
                }
            }
        }
        sort($revisions);
        $snapshot = (array) $s['initial_snapshot'];
        $sections = (array) $snapshot['sections'];
        $weather = (array) ($sections['weather'] ?? []);
        $weatherData = (array) ($weather['data'] ?? []);
        $sample = $weather['status'] === 'cached' && ($weatherData['kind'] ?? null) === 'forecast'
            ? (array) ($weatherData['sample'] ?? []) : [];
        $conditions = [];
        foreach (self::NUMBERS as $key) {
            $value = $sample[$key] ?? null;
            if ((is_int($value) || is_float($value)) && is_finite((float) $value)) {
                $conditions[$key] = $value;
            }
        }
        $names = array_values(array_unique($species));
        sort($names);
        $categories = array_values(array_unique($categories));
        sort($categories);
        return [
            'projection_version' => self::VERSION,
            'revision' => hash('sha256', json_encode([$session['version'], $revisions], JSON_THROW_ON_ERROR)),
            'started_at' => $start->format(DATE_ATOM), 'ended_at' => $end->format(DATE_ATOM),
            'duration_seconds' => max(0, $end->getTimestamp() - $start->getTimestamp()),
            'same_waterbody' => $waterbody !== null && ($input['waterbody_id'] ?? null) === $waterbody,
            'local_month' => $local === null ? null : (int) $local->format('n'),
            'local_start_minute' => $local === null ? null : (int) $local->format('G') * 60 + (int) $local->format('i'),
            'condition_kind' => 'saved_forecast', 'conditions' => (object) $conditions,
            'target_species' => $targetName, 'caught_species' => array_slice($names, 0, 16),
            'method' => in_array($input['method'] ?? null, self::METHODS, true) ? $input['method'] : null,
            'tackle_categories' => $categories,
            'catch_marks' => $count, 'known_quantity_sum' => $quantity, 'unknown_quantity_count' => $unknown,
            'has_catch_photo' => $hasPhoto, 'negative_experience' => ! $hasPhoto,
            'outcome_basis' => 'catch_photo_presence_not_verified_catch_total',
        ];
    }

    private static function text(mixed $value): string
    {
        if (!is_string($value)) {
            throw new UnexpectedValueException('Invalid history timestamp.');
        }
        return $value;
    }

    private static function species(mixed $value): ?string
    {
        return is_string($value) && preg_match('/^[A-Z][a-z]{1,40} [a-z]{1,40}$/D', $value) === 1 ? $value : null;
    }
}
