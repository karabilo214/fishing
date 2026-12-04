<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Application;

use App\Shared\Contracts\Media\MediaAttachments;
use App\Shared\Contracts\Sync\SyncAction;
use App\Shared\Contracts\Sync\SyncChange;
use App\Shared\Contracts\Sync\SyncResult;
use App\Shared\Contracts\Sync\SyncStatus;
use App\Shared\DTO\JsonObjectShape;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Carbon\CarbonImmutable;
use Closure;
use Illuminate\Contracts\Encryption\Encrypter;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Database\QueryException;
use Illuminate\Validation\ValidationException;
use SensitiveParameter;
use stdClass;
use Throwable;

/** Private, device-reported history. No recommendation, quota, provider or AI side effects. */
final readonly class FishingHistory
{
    public const array TABLES = ['fishing_session' => 'fishing_sessions', 'fishing_event' => 'fishing_session_events', 'fishing_place_photo' => 'fishing_place_photos'];

    public function __construct(private ConnectionInterface $db, private Encrypter $encryption, private FishingRules $rules, private MediaAttachments $media, private Pressure\PressureObservations $pressure) {}

    /** @param array<string,mixed> $data */
    public function apply(string $owner, string $entity, string $id, ?int $baseVersion, #[SensitiveParameter] array $data, SyncAction $action = SyncAction::Upsert, ?string $dataJson = null): SyncResult
    {
        return $this->transaction(function () use ($owner, $entity, $id, $baseVersion, $data, $action, $dataJson): SyncResult {
            $this->lock($owner);
            /** @var (stdClass&object{id:string,user_id:string,version:int,deleted:bool})|null $row */
            $row = $this->db->table(self::TABLES[$entity])->where('id', $id)->lockForUpdate()->first();
            if ($row !== null && $row->user_id !== $owner) {
                return SyncResult::rejected('not_found');
            }
            try {
                $shaped = JsonObjectShape::preserve($data, $dataJson);
                $this->validateOpaqueShapes($shaped, $dataJson !== null);
                $valid = match ($entity) {
                    'fishing_session' => $this->rules->session($owner, $id, $shaped),
                    'fishing_event' => $this->rules->event($owner, $id, $shaped),
                    default => $this->rules->photo($owner, $id, $shaped),
                };
                if ($row !== null && $baseVersion !== $row->version) {
                    // Creation UUIDs are idempotent for byte-equivalent normalized content only.
                    if ($baseVersion === null && $action === SyncAction::Upsert && $this->equal($this->payload($row), $valid)) {
                        return SyncResult::applied($row->version, $this->record($row));
                    }
                    return SyncResult::conflict($row->version, $this->record($row));
                }
                if ($row === null && $baseVersion !== null) {
                    return SyncResult::rejected('not_found');
                }
                if ($entity === 'fishing_session') {
                    if ($action === SyncAction::Delete) {
                        $valid['deleted'] = true;
                    }
                    $conflict = $this->saveSession($owner, $id, $valid, $row);
                    if ($conflict !== null) {
                        return $conflict;
                    }
                } elseif ($entity === 'fishing_event') {
                    $this->rules->require($action !== SyncAction::Delete || $this->rules->object($valid['event'])['deleted'] === true, 'deleted');
                    $this->saveEvent($owner, $id, $valid, $row);
                } else {
                    $this->rules->require($action !== SyncAction::Delete || $this->rules->object($valid['photo'])['deleted'] === true, 'deleted');
                    $this->savePhoto($owner, $id, $valid, $row);
                }
            } catch (ApiException $e) {
                if ($e->status >= 500) {
                    throw $e;
                }
                return SyncResult::rejected($e->errorCode);
            } catch (ValidationException $e) {
                /** @var array<string,list<string>> $errors */
                $errors = $e->errors();
                return SyncResult::rejected('validation_failed', $errors);
            }
            return SyncResult::applied($this->saved($entity, $id)->version, $this->record($this->saved($entity, $id)));
        });
    }

    /** @return array<string,mixed> */
    public function get(string $owner, string $entity, string $id): array
    {
        return $this->transaction(function () use ($owner, $entity, $id): array {
            $this->lock($owner);
            return $this->record($this->owned($owner, $entity, $id));
        });
    }

    /** @return array<string,mixed>|null */
    public function active(string $owner): ?array
    {
        return $this->transaction(function () use ($owner): ?array {
            $this->lock($owner);
            $row = $this->activeRow($owner);
            return $row === null ? null : $this->record($row);
        });
    }

    /** @return list<array<string,mixed>> */
    public function listing(string $owner, string $entity, ?string $after = null, ?string $session = null): array
    {
        return $this->transaction(function () use ($owner, $entity, $after, $session): array {
            $this->lock($owner);
            if ($session !== null) {
                $this->owned($owner, 'fishing_session', $session);
            }
            $q = $this->db->table(self::TABLES[$entity])->where('user_id', $owner)->where('deleted', false)->orderBy('id')->limit(50);
            if ($after !== null) {
                $q->where('id', '>', $after);
            }
            if ($session !== null) {
                $q->where('session_id', $session);
            }
            return array_values($q->get()->map(fn(stdClass $row): array => $this->record($row))->all());
        });
    }

    /** @return list<SyncChange> */
    public function changes(string $owner, string $entity, int $after, int $limit): array
    {
        return $this->transaction(function () use ($owner, $entity, $after, $limit): array {
            $this->lock($owner);
            return array_values($this->db->table(self::TABLES[$entity])->where('user_id', $owner)->where('sync_seq', '>', $after)->orderBy('sync_seq')->limit($limit)->get()->map(function (stdClass $row) use ($entity): SyncChange {
                /** @var stdClass&object{id:string,version:int,sync_seq:int,deleted:bool} $row */
                // Include the tombstone envelope in push conflicts; pull uses its generic deletion marker.
                return new SyncChange($row->sync_seq, $entity, $row->id, $row->version, $row->deleted, $this->record($row));
            })->all());
        });
    }

    /** @param array<string,mixed> $input
     * @return array{records:list<array<string,mixed>>}
     */
    public function resolve(string $owner, #[SensitiveParameter] array $input, ?string $inputJson = null): array
    {
        $input = JsonObjectShape::preserve($input, $inputJson);
        $this->rules->keys($input, ['selected_id', 'sessions', 'ended_at']);
        $items = $input['sessions'] ?? null;
        $this->rules->require(is_array($items) && array_is_list($items) && count($items) === 2, 'sessions');
        $selected = $input['selected_id'] ?? null;
        $ended = $this->rules->instant($input['ended_at'] ?? null);
        return $this->transaction(function () use ($owner, $items, $selected, $ended, $inputJson): array {
            $this->lock($owner);
            $ids = [];
            $prepared = [];
            foreach ($items as $item) {
                $item = $this->rules->object($item);
                $this->rules->keys($item, ['id', 'base_version', 'data']);
                $id = $item['id'] ?? null;
                $this->rules->require(is_string($id) && ! in_array($id, $ids, true), 'id');
                $ids[] = $id;
                $rawData = $this->rules->object($item['data'] ?? null);
                $this->validateOpaqueShapes($rawData, $inputJson !== null);
                $data = $this->rules->session($owner, $id, $rawData);
                /** @var (stdClass&object{id:string,user_id:string,started_at:string,ended_at:?string,deleted:bool})|null $row */
                $row = $this->db->table('fishing_sessions')->where('id', $id)->lockForUpdate()->first();
                if ($row !== null && $row->user_id !== $owner) {
                    throw ApiException::of(ErrorCode::NotFound);
                }
                $base = $item['base_version'] ?? null;
                $this->rules->require($base === null || is_int($base) && $base > 0, 'base_version');
                if ($row !== null) {
                    $current = $this->payload($row);
                    $this->immutableSession($current, $data);
                    if ($base !== $row->version) {
                        // Repeating the committed choice is safe; a different history still conflicts.
                        if (! ($id === $selected && $row->ended_at === null || $id !== $selected && $row->ended_at !== null && $this->rules->instant($this->rules->object($current['session'])['ended_at'])->equalTo($ended))) {
                            throw ApiException::of(ErrorCode::Conflict, extensions: ['record' => $this->record($row)]);
                        }
                    }
                    $this->rules->require(! $row->deleted, 'deleted');
                    if ($id === $selected) {
                        $this->rules->require($row->ended_at === null, 'selected_id');
                    } elseif ($row->ended_at !== null) {
                        // Never replace a prior completion receipt or its detection time.
                        $this->rules->require($current['completion_evidence'] === null && $this->rules->instant($this->rules->object($current['session'])['ended_at'])->equalTo($ended), 'ended_at');
                    }
                } else {
                    $this->rules->require($base === null, 'base_version');
                }
                $prepared[$id] = ['row' => $row, 'data' => $data];
            }
            $this->rules->require(is_string($selected) && in_array($selected, $ids, true), 'selected_id');
            $active = $this->activeRow($owner);
            if ($active !== null && ! in_array($active->id, $ids, true)) {
                throw ApiException::of(ErrorCode::Conflict, extensions: ['active' => $this->record($active)]);
            }
            // Close the non-selected record before inserting an active record (partial uniqueness).
            foreach ([...array_values(array_filter($ids, fn(string $id): bool => $id !== $selected)), $selected] as $id) {
                $entry = $prepared[$id];
                $data = $entry['data'];
                if ($id !== $selected) {
                    $this->rules->require($data['completion_evidence'] === null, 'completion_evidence');
                    $session = $this->rules->object($data['session']);
                    $session['ended_at'] = $ended->format('Y-m-d\TH:i:s.u\Z');
                    $data['session'] = $session;
                } else {
                    $this->rules->require($this->rules->object($data['session'])['ended_at'] === null && $data['completion_evidence'] === null, 'selected_id');
                }
                $valid = $this->rules->session($owner, $id, $data);
                $this->saveSession($owner, $id, $valid, $entry['row'], true);
            }
            return ['records' => array_map(fn(string $id): array => $this->record($this->saved('fishing_session', $id)), $ids)];
        });
    }

    /** @param array<string,mixed> $data */
    private function saveSession(string $owner, string $id, array $data, ?stdClass $row, bool $resolving = false): ?SyncResult
    {
        $s = $this->rules->object($data['session']);
        if (($data['deleted'] ?? false) === true) {
            // Deletion is terminal. Preserve the accepted history and children.
            $retained = $row === null ? $data : $this->payload($row);
            $retained['deleted'] = true;
            $history = $this->rules->object($retained['session']);
            $this->persist('fishing_session', $owner, $id, $retained, [
                'started_at' => $this->rules->instant($history['started_at']),
                'ended_at' => $history['ended_at'] === null ? null : $this->rules->instant($history['ended_at']),
                'deleted' => true,
            ], $row);
            return null;
        }
        if ($row !== null && $row->deleted) {
            /** @var stdClass&object{version:int} $row */
            return SyncResult::conflict($row->version, $this->record($row));
        }
        if ($row !== null) {
            $old = $this->payload($row);
            $this->immutableSession($old, $data);
            $oldSession = $this->rules->object($old['session']);
            // Comparison can accept equivalent DTO time formats; the source document stays immutable.
            foreach (['started_at', 'input', 'initial_snapshot'] as $field) {
                $s[$field] = $oldSession[$field];
            }
            if ($oldSession['ended_at'] !== null) {
                $this->rules->require($this->sameInstant($oldSession['ended_at'], $s['ended_at']) && $this->sameEvidence($old['completion_evidence'], $data['completion_evidence']), 'ended_at');
                $s['ended_at'] = $oldSession['ended_at'];
                $data['completion_evidence'] = $old['completion_evidence'];
            }
            $data['session'] = $s;
        }
        if ($s['ended_at'] === null && ! $resolving) {
            $active = $this->activeRow($owner);
            if ($active !== null && $active->id !== $id) {
                return new SyncResult(SyncStatus::Conflict, 0, ['active_conflict' => true, 'active' => $this->record($active)], code: 'session_active_conflict');
            }
        }
        if ($s['ended_at'] !== null) {
            $end = $this->rules->instant($s['ended_at']);
            // Late catch details are permitted; quick sensor/event observations may not lie after completion.
            $invalid = $this->db->table('fishing_session_events')->where('user_id', $owner)->where('session_id', $id)->get()->contains(function (stdClass $event) use ($end): bool {
                $e = $this->rules->object($this->payload($event)['event']);
                return ! ($e['late_entry'] ?? false) && ($this->rules->instant($e['recorded_at']) > $end || ($e['point_received_at'] ?? null) !== null && $this->rules->instant($e['point_received_at']) > $end);
            });
            $this->rules->require(! $invalid, 'ended_at');
        }
        $this->persist('fishing_session', $owner, $id, $data, ['started_at' => $this->rules->instant($s['started_at']), 'ended_at' => $s['ended_at'] === null ? null : $this->rules->instant($s['ended_at']), 'deleted' => false], $row);
        return null;
    }

    /** @param array<string,mixed> $data */
    private function saveEvent(string $owner, string $id, array $data, ?stdClass $row): void
    {
        $e = $this->rules->object($data['event']);
        /** @var string $sessionId */
        $sessionId = $e['session_id'];
        $parent = $this->parent($owner, $sessionId);
        $start = CarbonImmutable::parse($parent->started_at);
        $this->rules->require($this->rules->instant($e['occurred_at']) >= $start && $this->rules->instant($e['recorded_at']) >= $start, 'occurred_at');
        if ($parent->ended_at !== null && ! ($e['late_entry'] ?? false)) {
            $end = CarbonImmutable::parse($parent->ended_at);
            $this->rules->require($this->rules->instant($e['recorded_at']) <= $end, 'recorded_at');
            if (($e['point_received_at'] ?? null) !== null) {
                $this->rules->require($this->rules->instant($e['point_received_at']) <= $end, 'point_received_at');
            }
            if ($e['deleted'] && $e['type'] !== 'catch') {
                $this->rules->require($this->rules->instant($data['mutation_recorded_at']) <= $end, 'mutation_recorded_at');
            }
        }
        if ($data['catch_details'] !== null) {
            $details = $this->rules->object($data['catch_details']);
            $catchInput = $this->rules->object($details['input']);
            if (($catchInput['caught_at'] ?? null) !== null) {
                $caught = $this->rules->instant($catchInput['caught_at']);
                $this->rules->require($caught >= $start && ($parent->ended_at === null || $caught <= CarbonImmutable::parse($parent->ended_at)), 'caught_at');
            }
        }
        if ($row !== null) {
            $old = $this->payload($row);
            foreach (['id', 'owner_id', 'session_id', 'type', 'occurred_at', 'recorded_at', 'time_source', 'local_ordinal', 'location_event_id', 'request_fingerprint', 'origin', 'late_entry'] as $field) {
                $previous = $this->rules->object($old['event'])[$field] ?? null;
                $incoming = $e[$field] ?? null;
                $time = in_array($field, ['occurred_at', 'recorded_at'], true);
                $this->rules->require($time ? $this->sameInstant($previous, $incoming) : $this->equal($previous, $incoming), $field);
                if ($time) {
                    $e[$field] = $previous;
                }
            }
            if (($old['origin_device_id'] ?? null) !== null) {
                $this->rules->require($old['origin_device_id'] === $data['origin_device_id'], 'origin_device_id');
            }
            if ($e['type'] !== 'point_change') {
                $this->rules->require($this->equal($this->rules->object($old['event'])['place'], $e['place']), 'place');
            }
            $this->rules->require(($old['catch_details'] ?? null) === null || $data['catch_details'] !== null, 'catch_details');
            if (($old['catch_details'] ?? null) !== null && $data['catch_details'] !== null) {
                foreach (['created_at', 'initial_save_fingerprint'] as $field) {
                    $previous = $this->rules->object($old['catch_details'])[$field];
                    $detail = $this->rules->object($data['catch_details']);
                    $this->rules->require($field === 'created_at' ? $this->sameInstant($previous, $detail[$field]) : $this->equal($previous, $detail[$field]), $field);
                    if ($field === 'created_at') {
                        $detail[$field] = $previous;
                        $data['catch_details'] = $detail;
                    }
                }
            }
        }
        $location = $e['location_event_id'] ?? null;
        if ($location !== null && $location !== $id) {
            $source = $this->db->table('fishing_session_events')->where('id', $location)->first();
            if ($source !== null && $source->user_id !== $owner) {
                throw ApiException::of(ErrorCode::NotFound);
            }
            if ($source === null) {
                throw new ApiException('session_dependency_pending', 503, 'Fishing history dependency not available');
            }
            $this->rules->require($source->session_id === $e['session_id'] && $source->kind === 'point_change', 'location_event_id');
        }
        $data['event'] = $e;
        /** @var list<string> $photos */
        $photos = $e['deleted'] ? [] : $data['photo_ids'];
        $this->checkPhotos($owner, $photos);
        $this->persist('fishing_event', $owner, $id, $data, ['session_id' => $e['session_id'], 'kind' => $e['type'], 'occurred_at' => $this->rules->instant($e['occurred_at']), 'recorded_at' => $this->rules->instant($e['recorded_at']), 'mutation_recorded_at' => $this->rules->instant($data['mutation_recorded_at']), 'deleted' => $e['deleted']], $row);
        $this->links($owner, 'fishing_event', $id, $photos);
    }

    /** @param array<string,mixed> $data */
    private function savePhoto(string $owner, string $id, array $data, ?stdClass $row): void
    {
        $p = $this->rules->object($data['photo']);
        /** @var string $sessionId */
        $sessionId = $p['session_id'];
        $parent = $this->parent($owner, $sessionId);
        $this->rules->require($this->rules->instant($p['linked_at']) >= CarbonImmutable::parse($parent->started_at), 'linked_at');
        if ($row !== null) {
            $old = $this->rules->object($this->payload($row)['photo']);
            foreach (['id', 'owner_id', 'session_id', 'media_id', 'local_processed_sha256', 'canonical_source_sha256', 'linked_at', 'source'] as $field) {
                $previous = $old[$field] ?? null;
                $incoming = $p[$field] ?? null;
                $this->rules->require($field === 'linked_at' ? $this->sameInstant($previous, $incoming) : $this->equal($previous, $incoming), $field);
                if ($field === 'linked_at') {
                    $p[$field] = $previous;
                }
            }
        }
        $data['photo'] = $p;
        /** @var list<string> $photos */
        $photos = $p['deleted'] || $data['media_id'] === null ? [] : [$data['media_id']];
        $this->checkPhotos($owner, $photos);
        $this->persist('fishing_place_photo', $owner, $id, $data, ['session_id' => $p['session_id'], 'deleted' => $p['deleted']], $row);
        $this->links($owner, 'fishing_place_photo', $id, $photos);
    }

    /** @param array<string,mixed> $old
     * @param array<string,mixed> $data
     */
    private function immutableSession(array $old, array $data): void
    {
        foreach (['id', 'owner_id', 'started_at', 'input', 'initial_snapshot'] as $field) {
            $previous = $this->rules->object($old['session'])[$field];
            $incoming = $this->rules->object($data['session'])[$field];
            if ($field === 'started_at') {
                $this->rules->require($this->sameInstant($previous, $incoming), $field);
                continue;
            }
            if ($field === 'initial_snapshot') {
                $previous = $this->snapshotComparison($previous);
                $incoming = $this->snapshotComparison($incoming);
            }
            if ($field === 'input') {
                $previous = $this->rules->object($previous);
                $incoming = $this->rules->object($incoming);
                if (($previous['place_context'] ?? null) === null) {
                    unset($previous['place_context']);
                }
                if (($incoming['place_context'] ?? null) === null) {
                    unset($incoming['place_context']);
                }
            }
            $this->rules->require($this->equal($previous, $incoming), $field);
        }
    }


    private function sameInstant(mixed $a, mixed $b): bool
    {
        return $a === null || $b === null ? $a === $b : $this->rules->instant($a)->equalTo($this->rules->instant($b));
    }

    /** Compares only wrapper timestamps; opaque provider values stay untouched.
     * @return array<string,mixed>
     */
    private function snapshotComparison(mixed $snapshot): array
    {
        $value = $this->rules->object($snapshot);
        $value['captured_at'] = $this->rules->instant($value['captured_at'] ?? null)->format('Y-m-d\TH:i:s.u\Z');
        $sections = $this->rules->object($value['sections'] ?? null);
        foreach ($sections as $key => $section) {
            $section = $this->rules->object($section);
            if (($section['cached_at'] ?? null) !== null) {
                $section['cached_at'] = $this->rules->instant($section['cached_at'])->format('Y-m-d\TH:i:s.u\Z');
            }
            $sections[$key] = $section;
        }
        $value['sections'] = $sections;
        return $value;
    }

    private function sameEvidence(mixed $a, mixed $b): bool
    {
        if ($a === null || $b === null) {
            return $a === $b;
        }
        $previous = $this->rules->object($a);
        $incoming = $this->rules->object($b);
        foreach (['candidate_at', 'observed_at', 'received_at', 'detected_at'] as $field) {
            $this->rules->require($this->sameInstant($previous[$field] ?? null, $incoming[$field] ?? null), $field);
            $incoming[$field] = $previous[$field];
        }
        return $this->equal($previous, $incoming);
    }

    /** @param array<string,mixed> $data
     * @param array<string,mixed> $columns
     */
    private function persist(string $entity, string $owner, string $id, array $data, array $columns, ?stdClass $row): void
    {
        if ($row !== null && $this->equal($this->payload($row), $data)) {
            return;
        }
        $values = [...$columns, 'payload_ciphertext' => $this->encryption->encrypt(json_encode($data, JSON_THROW_ON_ERROR), false), 'updated_at' => now()];
        if ($row === null) {
            $this->db->table(self::TABLES[$entity])->insert(['id' => $id, 'user_id' => $owner, 'created_at' => now(), ...$values]);
        } else {
            $this->db->table(self::TABLES[$entity])->where('id', $id)->where('user_id', $owner)->update($values);
        }
        if ($entity !== 'fishing_place_photo') {
            /** @var string $sessionId */
            $sessionId = $entity === 'fishing_session' ? $id : $columns['session_id'];
            $this->pressure->refresh($owner, $sessionId);
        }
    }

    /** @param list<string> $ids */
    private function checkPhotos(string $owner, array $ids): void
    {
        $this->rules->require(array_diff($ids, $this->media->lockOwned($owner, $ids)) === [], 'photo_ids');
    }

    /** @param list<string> $ids */
    private function links(string $owner, string $entity, string $id, array $ids): void
    {
        $this->db->table('fishing_media_links')->where('user_id', $owner)->where('entity', $entity)->where('record_id', $id)->delete();
        foreach ($ids as $media) {
            $this->db->table('fishing_media_links')->insert(['user_id' => $owner, 'entity' => $entity, 'record_id' => $id, 'media_id' => $media]);
        }
    }

    private function lock(string $owner): void
    {
        $this->media->lockOwned($owner, []);
        if ($this->db->table('users')->where('id', $owner)->lockForUpdate()->first() === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }
    }

    /** @return stdClass&object{id:string,user_id:string,started_at:string,ended_at:?string,deleted:bool} */
    private function parent(string $owner, string $id): stdClass
    {
        /** @var (stdClass&object{id:string,user_id:string,started_at:string,ended_at:?string,deleted:bool})|null $row */
        $row = $this->db->table('fishing_sessions')->where('id', $id)->lockForUpdate()->first();
        if ($row !== null && $row->user_id !== $owner) {
            throw ApiException::of(ErrorCode::NotFound);
        }
        if ($row === null) {
            throw new ApiException('session_dependency_pending', 503, 'Fishing history dependency not available');
        }
        $this->rules->require(! $row->deleted, 'session_id');
        return $row;
    }

    private function activeRow(string $owner): ?stdClass
    {
        return $this->db->table('fishing_sessions')->where('user_id', $owner)->whereNull('ended_at')->where('deleted', false)->lockForUpdate()->first();
    }

    private function owned(string $owner, string $entity, string $id): stdClass
    {
        return $this->db->table(self::TABLES[$entity])->where('id', $id)->where('user_id', $owner)->lockForUpdate()->first() ?? throw ApiException::of(ErrorCode::NotFound);
    }

    /** @return stdClass&object{version:int} */
    private function saved(string $entity, string $id): stdClass
    {
        /** @var stdClass&object{version:int} $row */
        $row = $this->db->table(self::TABLES[$entity])->where('id', $id)->first();
        return $row;
    }

    /** @return array<string,mixed> */
    public function record(stdClass $row): array
    {
        /** @var stdClass&object{id:string,version:int,deleted:bool} $row */
        return ['id' => $row->id, 'version' => $row->version, 'deleted' => $row->deleted, ...$this->payload($row)];
    }

    /** @return array<string,mixed> */
    private function payload(stdClass $row): array
    {
        /** @var stdClass&object{payload_ciphertext:string} $row */
        try {
            $plain = $this->encryption->decrypt($row->payload_ciphertext, false);
            if (! is_string($plain)) {
                throw ApiException::of(ErrorCode::ServiceUnavailable);
            }
            $decoded = json_decode($plain, false, 512, JSON_THROW_ON_ERROR);
            if (! $decoded instanceof stdClass) {
                throw ApiException::of(ErrorCode::ServiceUnavailable);
            }
            /** @var array<string,mixed> $data */
            $data = (array) $this->shapeSafeArrays($decoded);
            return $data;
        } catch (Throwable) {
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }
    }


    /** @param array<string,mixed> $data */
    private function validateOpaqueShapes(array $data, bool $hasRawShape): void
    {
        if (! $hasRawShape) {
            return;
        }
        foreach (['session' => 'initial_snapshot', 'event' => 'point_snapshot'] as $body => $field) {
            if (! isset($data[$body])) {
                continue;
            }
            $value = $this->rules->object($data[$body]);
            if (($value[$field] ?? null) === null) {
                continue;
            }
            $snapshot = $this->rules->object($value[$field]);
            $sections = $this->rules->object($snapshot['sections'] ?? null);
            foreach ($sections as $section) {
                $section = $this->rules->object($section);
                foreach (['data', 'scope'] as $key) {
                    $this->rules->require(($section[$key] ?? null) === null || $section[$key] instanceof stdClass, $key);
                }
            }
        }
    }

    private function shapeSafeArrays(mixed $value): mixed
    {
        $object = $value instanceof stdClass;
        if ($object) {
            $value = (array) $value;
        }
        if (! is_array($value)) {
            return $value;
        }
        $mapped = array_map($this->shapeSafeArrays(...), $value);
        return $object && ($value === [] || array_is_list($value)) ? (object) $mapped : $mapped;
    }

    private function equal(mixed $a, mixed $b): bool
    {
        return $this->canonical($a) === $this->canonical($b);
    }

    private function canonical(mixed $value): string
    {
        $sort = function (mixed $item) use (&$sort): mixed {
            $wasObject = $item instanceof stdClass;
            if ($wasObject) {
                $item = (array) $item;
            }
            if (! is_array($item)) {
                return $item;
            }
            if (! array_is_list($item)) {
                ksort($item);
            }
            $sorted = array_map($sort, $item);
            return $wasObject ? (object) $sorted : $sorted;
        };
        return json_encode($sort($value), JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION);
    }

    /** @template T
     * @param Closure():T $work
     * @return T
     */
    private function transaction(Closure $work): mixed
    {
        try {
            return $this->db->transaction($work);
        } catch (QueryException) {
            // Driver exceptions include private bound values; do not retain their cause.
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }
    }
}
