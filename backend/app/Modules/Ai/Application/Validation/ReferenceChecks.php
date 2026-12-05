<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Validation;

use App\Modules\Ai\Application\Ranking\RankingInput;
use App\Shared\Contracts\Ai\AiObjectKind;
use App\Shared\Contracts\Ai\AiRejectionReason;
use App\Shared\Contracts\Ai\AiResponseRejected;
use App\Shared\Contracts\Operations\OperationContext;
use DateTimeImmutable;
use stdClass;

/** Necessary evidence checks only. Success is deliberately not a verified or publishable answer. */
final readonly class ReferenceChecks
{
    public function __construct(private ObjectAccess $access, private ?\App\Shared\Contracts\FishingHistory\PersonalHistory $history = null, private ?\App\Shared\Contracts\FishingHistory\ActiveFishingAdvice $activeSessions = null) {}

    /**
     * Zone IDs are supplied by the trusted zone-fact builder, never by model output.
     * @param list<string> $zoneIds
     */
    public function check(OperationContext $context, stdClass $input, stdClass $output, FactSnapshot $facts, DateTimeImmutable $now, array $zoneIds = []): void
    {
        $scope = $this->input($context, $input, $facts, $zoneIds);
        $tackle = $scope['tackle'];
        $zones = $scope['zones'];
        if (array_diff($facts->missingAt($now), ValidationValues::strings($output->missing_data)) !== []) {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
        $until = $output->valid_until === null ? null : FactSnapshot::instant($output->valid_until);
        if ($until !== null && $until <= $now) {
            throw new AiResponseRejected(AiRejectionReason::Freshness);
        }
        $ids = [];
        foreach (ValidationValues::objects($output->recommendations) as $recommendation) {
            if (in_array($recommendation->id, $ids, true)) {
                throw new AiResponseRejected(AiRejectionReason::Facts);
            }
            $ids[] = $recommendation->id;
            foreach (ValidationValues::strings($recommendation->tackle_ids) as $id) {
                if (! in_array(strtolower($id), $tackle, true)) {
                    throw new AiResponseRejected(AiRejectionReason::ObjectAccess);
                }
            }
            foreach (ValidationValues::strings($recommendation->zone_ids) as $id) {
                if (! in_array(strtolower($id), $zones, true)) {
                    throw new AiResponseRejected(AiRejectionReason::ObjectAccess);
                }
            }
            $sections = $facts->sectionsForSources(ValidationValues::strings($recommendation->source_ids));
            if ($sections !== []) {
                $expiry = $facts->expiry($sections, $now);
                if ($until !== null && ($expiry === null || $until > $expiry)) {
                    throw new AiResponseRejected(AiRejectionReason::Freshness);
                }
            }
        }
    }

    /**
     * @param list<string> $zoneIds
     * @return array{tackle: list<string>, zones: list<string>}
     */
    public function input(OperationContext $context, stdClass $input, FactSnapshot $facts, array $zoneIds = []): array
    {
        $owner = $context->userId;
        $waterbody = $facts->waterbodyId;
        $this->access->check($owner, AiObjectKind::Account, $owner);
        if ($waterbody !== null) {
            $this->access->check($owner, AiObjectKind::Waterbody, $waterbody, $waterbody);
        }
        if ($input->schema_version === 'ai-ranking-input/v1') {
            foreach ((new RankingInput($input, \Carbon\CarbonImmutable::now('UTC')))->candidates as $candidate) {
                $this->access->check($owner, AiObjectKind::Waterbody, $candidate['waterbody_id'], $candidate['waterbody_id']);
            }
        }
        $tackle = $this->contextRecords($owner, AiObjectKind::Tackle, ValidationValues::objects($input->tackle), $waterbody, $facts);
        $this->contextRecords($owner, AiObjectKind::Session, ValidationValues::objects($input->relevant_history), $waterbody, $facts);
        if ($input->schema_version === \App\Shared\Contracts\FishingHistory\PersonalHistory::INPUT_VERSION) {
            foreach (ValidationValues::objects($input->relevant_history) as $record) {
                if ($record->source_ids !== ['user_supplied_fishing_history'] || !$record->data instanceof stdClass || $this->history === null) {
                    throw new AiResponseRejected(AiRejectionReason::ObjectAccess);
                }
                /** @var array<string,mixed> $data */
                $data = get_object_vars($record->data);
                if (!$this->history->matches($owner, ValidationValues::text($record->id), $waterbody, $data)) {
                    throw new AiResponseRejected(AiRejectionReason::ObjectAccess);
                }
            }
        }
        if ($input->schema_version === \App\Shared\Contracts\FishingHistory\ActiveFishingAdvice::INPUT
            || ($input->schema_version === 'ai-place-photo-analysis-input/v4' && isset($context->payload['session_id']))) {
            $ref = $input->session_reference ?? null;
            $inputFacts = $input->facts ?? null;
            $sections = $inputFacts instanceof stdClass ? ($inputFacts->sections ?? null) : null;
            $section = $sections instanceof stdClass ? ($sections->session ?? null) : null;
            if (!$ref instanceof stdClass || !$section instanceof stdClass || !($section->data ?? null) instanceof stdClass
                || !is_string($ref->id ?? null) || !is_string($ref->revision ?? null)
                || $ref->id !== ($context->payload['session_id'] ?? null) || $ref->revision !== ($context->payload['source_revision'] ?? null)
                || ($input->request_context_digest ?? null) !== ($context->payload['context_digest'] ?? null)
                || $this->activeSessions === null) {
                throw new AiResponseRejected(AiRejectionReason::Binding);
            }
            /** @var array<string,mixed> $sessionData */
            $sessionData = get_object_vars($section->data);
            $targetSpecies = $context->payload['target_species'] ?? null;
            if (($targetSpecies !== null && !is_string($targetSpecies))
                || !$this->activeSessions->matches($owner, $ref->id, $ref->revision, $facts->collectedAt, $sessionData, $targetSpecies)) {
                throw new AiResponseRejected(AiRejectionReason::Freshness);
            }
        }
        $this->contextSources(ValidationValues::objects($input->constraints), $facts);
        foreach (ValidationValues::objects($input->photos) as $photo) {
            $this->access->check($owner, AiObjectKind::Photo, ValidationValues::text($photo->id), $waterbody, ValidationValues::text($photo->sha256));
        }
        $zones = array_map(strtolower(...), $zoneIds);
        foreach ($zones as $id) {
            $this->access->check($owner, AiObjectKind::Zone, $id, $waterbody);
        }
        return ['tackle' => $tackle, 'zones' => $zones];
    }

    /**
     * @param list<stdClass> $records
     * @return list<string>
     */
    private function contextRecords(string $owner, AiObjectKind $kind, array $records, ?string $waterbody, FactSnapshot $facts): array
    {
        $ids = [];
        foreach ($records as $record) {
            $this->access->check($owner, $kind, ValidationValues::text($record->id), $waterbody);
            $id = strtolower(ValidationValues::text($record->id));
            if (in_array($id, $ids, true)) {
                throw new AiResponseRejected(AiRejectionReason::ObjectAccess);
            }
            $ids[] = $id;
        }
        $this->contextSources($records, $facts);
        return $ids;
    }

    /** @param list<stdClass> $records */
    private function contextSources(array $records, FactSnapshot $facts): void
    {
        foreach ($records as $record) {
            $facts->sectionsForSources(ValidationValues::strings($record->source_ids));
        }
    }
}
