<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Application\NoBite;

use App\Modules\FishingSessions\Application\FishingHistory;
use App\Modules\FishingSessions\Application\Personalization\HistoryProjection;
use App\Shared\Contracts\FishingHistory\ActiveFishingAdvice;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use DateTimeImmutable;
use Illuminate\Database\ConnectionInterface;

/** Registered events only: missing marks never prove an absence of real bites. */
final readonly class ActiveAdviceSource implements ActiveFishingAdvice
{
    public function __construct(private ConnectionInterface $db, private FishingHistory $history) {}

    public function source(string $owner, string $session, DateTimeImmutable $at, ?string $targetSpecies = null): array
    {
        return $this->db->transaction(function () use ($owner, $session, $at, $targetSpecies): array {
            $this->db->table('users')->where('id', $owner)->lockForUpdate()->first();
            $row = $this->db->table('fishing_sessions')->where('id', $session)->where('user_id', $owner)->where('deleted', false)->first();
            if ($row === null) {
                throw ApiException::of(ErrorCode::NotFound);
            }
            if ($row->ended_at !== null) {
                throw ApiException::of(ErrorCode::Conflict);
            }
            $record = $this->history->record($row);
            $body = (array) $record['session'];
            /** @var array<string,mixed> $input */
            $input = (array) $body['input'];
            $start = new DateTimeImmutable(is_string($body['started_at']) ? $body['started_at'] : throw ApiException::of(ErrorCode::ServiceUnavailable));
            if ($start > $at) {
                throw ApiException::of(ErrorCode::Conflict);
            }
            $versions = [];
            $latestPointKey = '';
            $latestPoint = null;
            $counts = ['bite' => 0, 'catch' => 0, 'bait_change' => 0, 'point_change' => 0];
            foreach ($this->db->table('fishing_session_events')->where('user_id', $owner)->where('session_id', $session)->orderBy('id')->lazyById(100) as $event) {
                $recorded = $this->history->record($event);
                $e = (array) $recorded['event'];
                $versions[] = [$recorded['id'], $recorded['version']];
                if (!$e['deleted'] && is_string($e['type']) && isset($counts[$e['type']])) {
                    $counts[$e['type']]++;
                    if ($e['type'] === 'point_change') {
                        $pointKey = (is_string($e['occurred_at']) ? (new DateTimeImmutable($e['occurred_at']))->format('Y-m-d\TH:i:s.u\Z') : '') . ':' . (is_string($recorded['id']) ? $recorded['id'] : '');
                        if ($pointKey > $latestPointKey) {
                            $latestPointKey = $pointKey;
                            $latestPoint = ((array) $e['place'])['point'] ?? null;
                        }
                    }
                }
            }
            if ($latestPointKey !== '') {
                $input['section'] = null;
                $input['point'] = $latestPoint;
                $input['waterbody_id'] = null;
                $input['timezone'] = null;
            }
            $target = $targetSpecies ?? (((array) ($input['target_species'] ?? []))['scientific_name'] ?? null);
            return [
                'revision' => hash('sha256', json_encode([$record['version'], $versions], JSON_THROW_ON_ERROR)),
                'input' => $input,
                'data' => [
                    'elapsed_seconds' => $at->getTimestamp() - $start->getTimestamp(),
                    'registered_bite_marks' => $counts['bite'], 'registered_catch_marks' => $counts['catch'],
                    'bait_change_marks' => $counts['bait_change'], 'point_change_marks' => $counts['point_change'],
                    'method' => in_array($input['method'] ?? null, HistoryProjection::METHODS, true) ? $input['method'] : null,
                    'target_species' => is_string($target) && preg_match('/^[A-Z][a-z]{1,40} [a-z]{1,40}$/D', $target) === 1 ? $target : null,
                    'recording_completeness' => 'unknown', 'applied_tactics_known' => false,
                ],
            ];
        });
    }

    public function hasPlacePhoto(string $owner, string $session, string $media): bool
    {
        return $this->db->table('fishing_place_photos as p')->join('fishing_media_links as m', 'm.record_id', '=', 'p.id')
            ->where('p.user_id', $owner)->where('m.user_id', $owner)->where('m.entity', 'fishing_place_photo')
            ->where('p.session_id', $session)->where('m.media_id', $media)->where('p.deleted', false)->exists();
    }

    public function matches(string $owner, string $session, string $revision, DateTimeImmutable $at, array $data, ?string $targetSpecies = null): bool
    {
        try {
            $current = $this->source($owner, $session, $at, $targetSpecies);
            ksort($data);
            $expected = $current['data'];
            ksort($expected);
            return hash_equals($revision, $current['revision']) && $expected === $data;
        } catch (ApiException) {
            return false;
        }
    }
}
