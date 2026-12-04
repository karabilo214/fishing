<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Application;

use Carbon\CarbonImmutable;
use Illuminate\Validation\ValidationException;
use stdClass;
use Throwable;

/** Validates device-reported history, without promoting it to verified provider facts. */
final class FishingRules
{
    private const array SECTIONS = ['weather', 'pressure', 'moon', 'hydrology', 'depths', 'recommendation'];

    /** @param array<string,mixed> $data
     * @return array<string,mixed>
     */
    public function session(string $owner, string $id, array $data): array
    {
        $this->keys($data, ['session', 'completion_evidence', ...array_key_exists('deleted', $data) ? ['deleted'] : []]);
        $this->require(! array_key_exists('deleted', $data) || is_bool($data['deleted']), 'deleted');
        $s = $this->object($data['session'] ?? null);
        $this->keys($s, ['schema_version', 'id', 'owner_id', 'version', 'started_at', 'ended_at', 'input', 'initial_snapshot']);
        $this->identity($s, $owner, $id, 'fishing-session/v1');
        $start = $this->instant($s['started_at'] ?? null);
        $end = ($s['ended_at'] ?? null) === null ? null : $this->instant($s['ended_at']);
        $this->require($end === null || $end >= $start, 'ended_at');
        $this->input($this->object($s['input'] ?? null));
        $this->snapshot($this->object($s['initial_snapshot'] ?? null), $start);
        $receipt = $data['completion_evidence'] ?? null;
        if ($receipt !== null) {
            $this->evidence($owner, $id, $s, $this->object($receipt));
        }
        return ['session' => $s, 'completion_evidence' => $receipt, ...($data['deleted'] ?? false) ? ['deleted' => true] : []];
    }

    /** @param array<string,mixed> $data
     * @return array<string,mixed>
     */
    public function event(string $owner, string $id, array $data): array
    {
        $this->keys($data, ['event', 'catch_details', 'photo_ids', 'mutation_recorded_at', 'origin_device_id']);
        $e = $this->object($data['event'] ?? null);
        $this->keys($e, ['schema_version', 'id', 'owner_id', 'version', 'session_id', 'type', 'occurred_at', 'recorded_at', 'time_source', 'local_ordinal', 'place', 'location_event_id', 'point_snapshot', 'point_received_at', 'request_fingerprint', 'deleted', 'origin', 'late_entry']);
        $this->identity($e, $owner, $id, 'fishing-session-event/v1');
        $this->uuid($e['session_id'] ?? null);
        $this->require(in_array($e['type'] ?? null, ['bite', 'catch', 'bait_change', 'point_change'], true), 'type');
        $occurred = $this->instant($e['occurred_at'] ?? null);
        $recorded = $this->instant($e['recorded_at'] ?? null);
        $mutation = $this->instant($data['mutation_recorded_at'] ?? null);
        $this->require($occurred <= $recorded && $recorded <= $mutation, 'mutation_recorded_at');
        $this->require(($e['time_source'] ?? null) === 'device_clock' && is_int($e['local_ordinal'] ?? null) && $e['local_ordinal'] > 0 && is_bool($e['deleted'] ?? null), 'event');
        $this->sha($e['request_fingerprint'] ?? null);
        $origin = $e['origin'] ?? 'quick_mark';
        $late = $e['late_entry'] ?? false;
        $this->require(in_array($origin, ['quick_mark', 'catch_details'], true) && is_bool($late) && (! $late || $origin === 'catch_details') && ($origin !== 'catch_details' || $e['type'] === 'catch'), 'origin');
        $place = $this->object($e['place'] ?? null);
        $this->keys($place, ['source', 'point']);
        $this->require(in_array($place['source'] ?? null, ['initial_context', 'device_grid', 'reported_unknown'], true), 'place');
        $point = $place['point'] ?? null;
        if ($point !== null) {
            $this->point($this->object($point));
        }
        $this->require(($place['source'] !== 'device_grid' || $point !== null) && ($place['source'] !== 'reported_unknown' || $point === null), 'place');
        if ($e['type'] === 'point_change') {
            $this->require(($e['location_event_id'] ?? null) === $id, 'location_event_id');
            $received = ($e['point_received_at'] ?? null) === null ? $occurred : $this->instant($e['point_received_at']);
            $this->require($received >= $occurred && $received <= $mutation, 'point_received_at');
            $this->snapshot($this->object($e['point_snapshot'] ?? null), $received);
        } else {
            $this->require(($e['point_snapshot'] ?? null) === null && ($e['point_received_at'] ?? null) === null, 'point_snapshot');
            if (($e['location_event_id'] ?? null) !== null) {
                $this->uuid($e['location_event_id']);
            }
        }
        if (($data['origin_device_id'] ?? null) !== null) {
            $this->uuid($data['origin_device_id']);
        }
        $photos = $this->ids($data['photo_ids'] ?? []);
        $details = $data['catch_details'] ?? null;
        $this->require($e['type'] === 'catch' || ($details === null && $photos === []), 'catch_details');
        if ($details !== null) {
            $details = $this->object($details);
            /** @var string $sessionId */
            $sessionId = $e['session_id'];
            $this->catchDetails($owner, $id, $sessionId, $details);
            $this->require($details['deleted'] === $e['deleted'], 'deleted');
            $this->require($this->instant($details['updated_at']) <= $mutation, 'mutation_recorded_at');
            $detailPhotos = $this->ids($this->object($details['input'])['photo_ids']);
            $this->require(array_diff($photos, $detailPhotos) === [], 'photo_ids');
        } else {
            $this->require($photos === [], 'photo_ids');
        }
        return ['event' => $e, 'catch_details' => $details, 'photo_ids' => $photos, 'mutation_recorded_at' => $data['mutation_recorded_at'], 'origin_device_id' => $data['origin_device_id'] ?? null];
    }

    /** @param array<string,mixed> $data
     * @return array<string,mixed>
     */
    public function photo(string $owner, string $id, array $data): array
    {
        $this->keys($data, ['photo', 'media_id']);
        $p = $this->object($data['photo'] ?? null);
        $this->keys($p, ['schema_version', 'id', 'owner_id', 'session_id', 'media_id', 'version', 'local_processed_sha256', 'canonical_source_sha256', 'linked_at', 'source', 'deleted']);
        $this->identity($p, $owner, $id, 'fishing-place-photo/v1');
        $this->uuid($p['session_id'] ?? null);
        $this->uuid($p['media_id'] ?? null);
        $this->sha($p['local_processed_sha256'] ?? null);
        if (($p['canonical_source_sha256'] ?? null) !== null) {
            $this->sha($p['canonical_source_sha256']);
        }
        $this->instant($p['linked_at'] ?? null);
        $this->require(in_array($p['source'] ?? null, ['camera', 'gallery'], true) && is_bool($p['deleted'] ?? null), 'photo');
        $media = $data['media_id'] ?? null;
        $this->require($media === null || $media === $p['media_id'], 'media_id');
        return ['photo' => $p, 'media_id' => $media];
    }

    /** @param array<string,mixed> $s */
    private function input(array $s): void
    {
        $this->keys($s, ['place_name', 'place_context', 'point', 'waterbody_id', 'section', 'target_species', 'method', 'timezone', 'language']);
        foreach (['place_name', 'method', 'timezone', 'language'] as $key) {
            $this->text($s[$key] ?? null, 500);
        }
        $this->require(($s['place_context'] ?? null) === null || $s['place_context'] === 'photo', 'place_context');
        foreach (['point', 'section'] as $key) {
            if (($s[$key] ?? null) !== null) {
                $this->point($this->object($s[$key]));
            }
        }
        if (($s['waterbody_id'] ?? null) !== null) {
            $this->uuid($s['waterbody_id']);
        }
        $this->require(($s['section'] ?? null) === null || ($s['waterbody_id'] ?? null) !== null, 'section');
        $this->require(($s['place_name'] ?? null) !== null || ($s['point'] ?? null) !== null || ($s['waterbody_id'] ?? null) !== null || ($s['place_context'] ?? null) === 'photo', 'input');
        if (($s['target_species'] ?? null) !== null) {
            $species = $this->object($s['target_species']);
            $this->keys($species, ['species_id', 'scientific_name', 'catalogue_version']);
            $this->uuid($species['species_id'] ?? null);
            $this->sha($species['catalogue_version'] ?? null);
            $this->text($species['scientific_name'] ?? null, 255, false);
        }
    }

    /** @param array<string,mixed> $s */
    private function snapshot(array $s, CarbonImmutable $at): void
    {
        $this->keys($s, ['schema_version', 'captured_at', 'sections']);
        $this->require(($s['schema_version'] ?? null) === 'fishing-initial-conditions/v1' && $this->instant($s['captured_at'] ?? null)->equalTo($at), 'initial_snapshot');
        $sections = $this->object($s['sections'] ?? null);
        $this->require(count($sections) === count(self::SECTIONS), 'sections');
        $this->keys($sections, self::SECTIONS);
        foreach ($sections as $section) {
            $item = $this->object($section);
            $this->keys($item, ['status', 'data', 'cached_at', 'scope', 'reason']);
            $this->require(in_array($item['status'] ?? null, ['cached', 'no_data'], true), 'status');
            $this->require(($item['reason'] ?? null) === null || is_string($item['reason']), 'reason');
            if ($item['status'] === 'cached') {
                $this->object($item['data'] ?? null);
            } else {
                $this->require(($item['data'] ?? null) === null, 'data');
                $this->require(is_string($item['reason'] ?? null), 'reason');
            }
            if (($item['cached_at'] ?? null) !== null) {
                $this->instant($item['cached_at']);
            }
            if (($item['scope'] ?? null) !== null) {
                $this->object($item['scope']);
            }
        }
    }

    /** @param array<string,mixed> $d */
    private function catchDetails(string $owner, string $id, string $session, array $d): void
    {
        $this->keys($d, ['schema_version', 'owner_id', 'session_id', 'event_id', 'version', 'input', 'created_at', 'updated_at', 'deleted', 'ai_snapshot', 'tackle_snapshots', 'photo_bindings', 'initial_save_fingerprint']);
        $this->require(($d['schema_version'] ?? null) === 'local-catch-details/v1' && ($d['owner_id'] ?? null) === $owner && ($d['event_id'] ?? null) === $id && ($d['session_id'] ?? null) === $session && is_int($d['version'] ?? null) && $d['version'] > 0 && is_bool($d['deleted'] ?? null), 'catch_details');
        $this->require($this->instant($d['created_at'] ?? null) <= $this->instant($d['updated_at'] ?? null), 'updated_at');
        $this->sha($d['initial_save_fingerprint'] ?? null);
        $input = $this->object($d['input'] ?? null);
        $this->keys($input, ['species', 'quantity', 'outcomes', 'group_total_weight_kg', 'individuals', 'caught_at', 'photo_ids', 'tackle_ids', 'notes']);
        $quantity = $input['quantity'] ?? null;
        $this->require($quantity === null || (is_int($quantity) && $quantity > 0), 'quantity');
        $outcomes = $input['outcomes'] ?? null;
        if ($outcomes !== null) {
            $outcomes = $this->object($outcomes);
            $this->keys($outcomes, ['retained', 'released', 'unknown']);
            foreach (['retained', 'released', 'unknown'] as $key) {
                $this->require(is_int($outcomes[$key] ?? null) && $outcomes[$key] >= 0, 'outcomes');
            }
            $this->require($quantity === null || array_sum($outcomes) === $quantity, 'outcomes');
        }
        $this->positive($input['group_total_weight_kg'] ?? null);
        $individuals = $this->listing($input['individuals'] ?? null);
        $this->require($quantity === null || count($individuals) <= $quantity, 'individuals');
        $seen = [];
        foreach ($individuals as $row) {
            $row = $this->object($row);
            $this->keys($row, ['id', 'actual_length_m', 'actual_weight_kg', 'length_type']);
            $this->uuid($row['id'] ?? null);
            $this->require(! in_array($row['id'], $seen, true), 'individuals');
            $seen[] = $row['id'];
            $this->positive($row['actual_length_m'] ?? null);
            $this->positive($row['actual_weight_kg'] ?? null);
            $this->require(($row['actual_length_m'] ?? null) !== null || ($row['actual_weight_kg'] ?? null) !== null, 'individuals');
            $this->require(($row['length_type'] ?? null) === null || in_array($row['length_type'], ['TL', 'FL', 'SL'], true), 'length_type');
        }
        $species = $input['species'] ?? null;
        if ($species !== null) {
            $species = $this->object($species);
            $this->keys($species, ['scientific_name', 'species_id', 'catalogue_version']);
            $this->text($species['scientific_name'] ?? null, 255, false);
            if (($species['species_id'] ?? null) !== null) {
                $this->uuid($species['species_id']);
                $this->sha($species['catalogue_version'] ?? null);
            }
            if (($species['catalogue_version'] ?? null) !== null) {
                $this->sha($species['catalogue_version']);
            }
        }
        if (($input['caught_at'] ?? null) !== null) {
            $this->instant($input['caught_at']);
        }
        $photos = $this->ids($input['photo_ids'] ?? null);
        $tackle = $this->ids($input['tackle_ids'] ?? null);
        $this->require(($input['notes'] ?? null) === null || is_string($input['notes']) && mb_strlen($input['notes']) <= 10000, 'notes');
        $bindings = $this->listing($d['photo_bindings'] ?? null);
        $bound = [];
        foreach ($bindings as $binding) {
            $binding = $this->object($binding);
            $this->keys($binding, ['media_id', 'local_processed_sha256', 'canonical_source_sha256']);
            $this->uuid($binding['media_id'] ?? null);
            $this->sha($binding['local_processed_sha256'] ?? null);
            if (($binding['canonical_source_sha256'] ?? null) !== null) {
                $this->sha($binding['canonical_source_sha256']);
            }
            /** @var string $mediaId */
            $mediaId = $binding['media_id'];
            $bound[] = $mediaId;
        }
        $this->require(count($bound) === count(array_unique($bound)) && array_diff($bound, $photos) === [], 'photo_bindings');
        $snapshots = $this->listing($d['tackle_snapshots'] ?? null);
        foreach ($snapshots as $snapshot) {
            $snapshot = $this->object($snapshot);
            $this->require(is_string($snapshot['id'] ?? null) && in_array($snapshot['id'], $tackle, true), 'tackle_snapshots');
        }
        // Preserved encrypted as client-reported history, never consumed as verified AI output.
        if (($d['ai_snapshot'] ?? null) !== null) {
            $this->aiSnapshot($this->object($d['ai_snapshot']));
        }
    }

    /** @param array<string,mixed> $s
     * @param array<string,mixed> $e
     */
    private function evidence(string $owner, string $id, array $s, array $e): void
    {
        $this->keys($e, ['schema_version', 'origin', 'owner_id', 'session_id', 'version', 'run_id', 'waterbody_id', 'kind', 'basis', 'candidate_at', 'observed_at', 'received_at', 'detected_at', 'waiting_seconds', 'revision', 'geometry_sha256', 'source_id', 'source_record', 'distance_m', 'accuracy_m', 'threshold_m']);
        $this->require(($e['schema_version'] ?? null) === 'fishing-auto-completion/v1' && ($e['origin'] ?? null) === 'auto_distance' && ($e['owner_id'] ?? null) === $owner && ($e['session_id'] ?? null) === $id && ($e['basis'] ?? null) === 'mapped_source_contour', 'completion_evidence');
        $this->require(is_int($e['version'] ?? null) && $e['version'] > 0, 'version');
        $this->uuid($e['run_id'] ?? null);
        $this->uuid($e['waterbody_id'] ?? null);
        $this->require(($this->object($s['input'])['waterbody_id'] ?? null) === $e['waterbody_id'], 'waterbody_id');
        $threshold = match ($e['kind'] ?? null) {
            'lake', 'reservoir', 'regulated_lake' => 1000, 'river' => 2000, 'sea', 'ocean' => 5000, default => null,
        };
        $givenThreshold = $e['threshold_m'] ?? null;
        $this->require((is_int($givenThreshold) || is_float($givenThreshold)) && $threshold !== null && (float) $givenThreshold === (float) $threshold && ($e['waiting_seconds'] ?? null) === 1800, 'threshold_m');
        foreach (['distance_m', 'accuracy_m'] as $key) {
            $this->positive($e[$key] ?? null, false);
        }
        /** @var int|float $distance */
        $distance = $e['distance_m'];
        /** @var int|float $accuracy */
        $accuracy = $e['accuracy_m'];
        $this->require($distance - $accuracy > $threshold, 'distance_m');
        $candidate = $this->instant($e['candidate_at'] ?? null);
        $observed = $this->instant($e['observed_at'] ?? null);
        $received = $this->instant($e['received_at'] ?? null);
        $detected = $this->instant($e['detected_at'] ?? null);
        $this->require($candidate >= $this->instant($s['started_at']) && $candidate <= $observed && $observed <= $received && $received <= $detected && $observed->diffInSeconds($received) < 60 && $received->diffInSeconds($detected) < 60 && $candidate->diffInSeconds($detected) >= 1800 && $this->instant($s['ended_at'] ?? null)->equalTo($detected), 'detected_at');
        $this->sha($e['geometry_sha256'] ?? null);
        $this->sha($e['revision'] ?? null);
        $this->text($e['source_id'] ?? null, 255, false);
        $this->text($e['source_record'] ?? null, 255, false);
        $revision = hash('sha256', json_encode([$e['waterbody_id'], $e['kind'], $e['source_id'], $e['source_record'], $e['geometry_sha256']], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR));
        /** @var string $actualRevision */
        $actualRevision = $e['revision'];
        $this->require(hash_equals($revision, $actualRevision), 'revision');
    }

    /** @param array<string,mixed> $data */
    private function identity(array $data, string $owner, string $id, string $schema): void
    {
        $this->require(preg_match('/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/D', $id) === 1, 'id');
        $this->require(($data['schema_version'] ?? null) === $schema && ($data['owner_id'] ?? null) === $owner && ($data['id'] ?? null) === $id && is_int($data['version'] ?? null) && $data['version'] > 0, 'identity');
    }


    /** @param array<string,mixed> $point */
    private function point(array $point): void
    {
        $this->keys($point, ['latitude', 'longitude', 'precision']);
        foreach (['latitude' => 90, 'longitude' => 180] as $key => $maximum) {
            $value = $point[$key] ?? null;
            $this->require((is_int($value) || is_float($value)) && is_finite((float) $value) && abs($value) <= $maximum, 'point');
        }
        $this->require(($point['precision'] ?? null) === 'grid_0.01_degree', 'precision');
    }

    /** Preserved as client-reported history; this is not server AI verification.
     * @param array<string,mixed> $s
     */
    private function aiSnapshot(array $s): void
    {
        $this->keys($s, ['schema_version', 'recognition_id', 'media_id', 'source_sha256', 'task_version', 'checked_at', 'confirmed_at', 'recognition_sha256', 'review_sha256', 'identification', 'alternatives', 'length', 'weight', 'status', 'data_quality', 'warnings', 'reviewed_species']);
        $this->require(($s['schema_version'] ?? null) === 'catch-ai-snapshot/v1', 'ai_snapshot');
        $this->uuid($s['recognition_id'] ?? null);
        $this->uuid($s['media_id'] ?? null);
        foreach (['source_sha256', 'recognition_sha256', 'review_sha256'] as $key) {
            $this->sha($s[$key] ?? null);
        }
        $this->text($s['task_version'] ?? null, 255, false);
        $this->instant($s['checked_at'] ?? null);
        $this->instant($s['confirmed_at'] ?? null);
        foreach (['length' => ['lower_m', 'upper_m'], 'weight' => ['lower_kg', 'upper_kg']] as $key => [$low, $high]) {
            if (($s[$key] ?? null) === null) {
                continue;
            }
            $range = $this->object($s[$key]);
            foreach ([$low, $high] as $bound) {
                $value = $range[$bound] ?? null;
                $this->require((is_int($value) || is_float($value)) && is_finite((float) $value) && $value >= 0, 'range');
            }
            $this->require($range[$low] < $range[$high] && is_string($range['reason'] ?? null), 'range');
            $confidence = $range['confidence'] ?? null;
            $this->require($confidence === null || (is_int($confidence) || is_float($confidence)) && is_finite((float) $confidence) && $confidence >= 0 && $confidence <= 1, 'confidence');
        }
    }

    public function instant(mixed $value): CarbonImmutable
    {
        $this->require(is_string($value) && preg_match('/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,6})?Z$/D', $value) === 1, 'timestamp');
        try {
            $time = CarbonImmutable::parse($value)->utc();
        } catch (Throwable) {
            throw ValidationException::withMessages(['timestamp' => ['A valid UTC instant is required.']]);
        }
        $this->require($time->format('Y-m-d\TH:i:s') === substr($value, 0, 19), 'timestamp');
        return $time;
    }

    /** @param array<string,mixed> $data
     * @param list<string> $allowed
     */
    public function keys(array $data, array $allowed): void
    {
        $this->require(array_diff(array_keys($data), $allowed) === [], 'fields');
        $this->require(strlen(json_encode($data, JSON_THROW_ON_ERROR)) <= 2097152, 'payload');
    }

    /** @return array<string,mixed> */
    public function object(mixed $value): array
    {
        $wasObject = $value instanceof stdClass;
        if ($wasObject) {
            $value = (array) $value;
        }
        $this->require(is_array($value) && ($wasObject || $value === [] || ! array_is_list($value)), 'object');
        /** @var array<string,mixed> $value */
        return $value;
    }

    /** @return list<mixed> */
    private function listing(mixed $value): array
    {
        $this->require(is_array($value) && array_is_list($value), 'list');
        return $value;
    }

    /** @return list<string> */
    private function ids(mixed $value): array
    {
        $ids = [];
        foreach ($this->listing($value) as $id) {
            $this->uuid($id);
            $ids[] = $id;
        }
        $this->require(count($ids) === count(array_unique($ids)), 'ids');
        /** @var list<string> $ids */
        return $ids;
    }

    /** @phpstan-assert string $value */
    private function uuid(mixed $value): void
    {
        $this->require(is_string($value) && preg_match('/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/D', $value) === 1, 'uuid');
    }

    /** @phpstan-assert string $value */
    private function sha(mixed $value): void
    {
        $this->require(is_string($value) && preg_match('/^[a-f0-9]{64}$/D', $value) === 1, 'sha256');
    }

    private function text(mixed $value, int $limit, bool $nullable = true): void
    {
        $this->require($nullable && $value === null || is_string($value) && trim($value) !== '' && mb_strlen($value) <= $limit, 'text');
    }

    private function positive(mixed $value, bool $nullable = true): void
    {
        $this->require($nullable && $value === null || (is_int($value) || is_float($value)) && is_finite((float) $value) && $value > 0, 'measurement');
    }

    /** @phpstan-assert true $condition */
    public function require(bool $condition, string $field): void
    {
        if (! $condition) {
            throw ValidationException::withMessages([$field => ['Invalid fishing history field.']]);
        }
    }
}
