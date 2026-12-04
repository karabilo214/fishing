<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Application\Pressure;

use Illuminate\Contracts\Encryption\Encrypter;
use Illuminate\Database\ConnectionInterface;
use stdClass;
use UnexpectedValueException;

/** Transactional source replacement and tombstones for a future private aggregate consumer. */
final readonly class PressureObservations
{
    public function __construct(private ConnectionInterface $db, private Encrypter $encryption, private PressureProjection $projection) {}

    /** Caller holds the owner lock used by history writes and consent changes. */
    public function refresh(string $owner, string $sessionId): void
    {
        $consent = $this->db->table('fishing_pressure_consents')->where('user_id', $owner)->value('enabled') === true;
        $session = $this->db->table('fishing_sessions')->where('user_id', $owner)->where('id', $sessionId)->first();
        $old = $this->db->table('fishing_pressure_observations')->where('user_id', $owner)->where('session_id', $sessionId)->first();
        if (!$consent || $session === null || $session->deleted) {
            if ($old !== null && !$old->deleted) {
                $this->db->table('fishing_pressure_observations')->where('session_id', $sessionId)->update([
                    'deleted' => true, 'payload_ciphertext' => null, 'updated_at' => now(),
                ]);
            }
            return;
        }
        $events = [];
        foreach ($this->db->table('fishing_session_events')->where('user_id', $owner)->where('session_id', $sessionId)->orderBy('id')->lazyById(100) as $row) {
            $events[] = $this->record($row);
        }
        $data = $this->projection->build($this->record($session), $events);
        if ($old !== null && !$old->deleted && $old->source_revision === $data['source_revision']) {
            return;
        }
        $values = [
            'source_revision' => $data['source_revision'], 'deleted' => false,
            'payload_ciphertext' => $this->encryption->encrypt(json_encode($data, JSON_THROW_ON_ERROR), false),
            'updated_at' => now(),
        ];
        if ($old === null) {
            $this->db->table('fishing_pressure_observations')->insert(['session_id' => $sessionId, 'user_id' => $owner, 'created_at' => now(), ...$values]);
        } else {
            $this->db->table('fishing_pressure_observations')->where('session_id', $sessionId)->update($values);
        }
    }

    /** Replaying a rebuild preserves the revision if the source did not change. */
    public function rebuild(string $owner): void
    {
        foreach ($this->db->table('fishing_sessions')->where('user_id', $owner)->orderBy('id')->lazyById(100) as $session) {
            /** @var stdClass&object{id:string} $session */
            $this->refresh($owner, $session->id);
        }
    }

    private function plain(stdClass $row): string
    {
        /** @var stdClass&object{payload_ciphertext:string} $row */
        $plain = $this->encryption->decrypt($row->payload_ciphertext, false);
        if (!is_string($plain)) {
            throw new UnexpectedValueException('Invalid observation source.');
        }
        return $plain;
    }

    /** @return array<string,mixed> */
    private function record(stdClass $row): array
    {
        /** @var array<string,mixed> $data */
        $data = json_decode($this->plain($row), true, flags: JSON_THROW_ON_ERROR);
        return ['id' => $row->id, 'version' => $row->version, ...$data];
    }
}
