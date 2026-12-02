<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Ranking;

use App\Modules\Ai\Application\Validation\FactSnapshot;
use App\Modules\Ai\Application\Validation\ValidationValues;
use App\Shared\Contracts\Ai\AiRejectionReason;
use App\Shared\Contracts\Ai\AiResponseRejected;
use DateTimeImmutable;
use stdClass;

/** Candidate aliases are server-owned. Each candidate retains an independent daily evidence scope. */
final readonly class RankingInput
{
    /** @var array<string, array{waterbody_id: string, facts: stdClass, input_json: string}> */
    public array $candidates;

    public function __construct(stdClass $input, DateTimeImmutable $now)
    {
        if (! $input->facts instanceof stdClass || ! $input->facts->sections instanceof stdClass) {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
        $result = [];
        $ids = [];
        $used = [];
        foreach (ValidationValues::objects($input->candidates) as $candidate) {
            $key = ValidationValues::text($candidate->id);
            $id = strtolower(ValidationValues::text($candidate->waterbody_id));
            if (isset($result[$key]) || in_array($id, $ids, true)) {
                throw new AiResponseRejected(AiRejectionReason::Facts);
            }
            $sections = new stdClass();
            $gaps = [];
            foreach (get_object_vars($input->facts->sections) as $name => $section) {
                if (str_starts_with($name, $key . '_')) {
                    $base = substr($name, strlen($key) + 1);
                    $sections->{$base} = $section;
                    $used[] = $name;
                    if (in_array($name, ValidationValues::strings($input->facts->gaps), true)) {
                        $gaps[] = $base;
                    }
                }
            }
            if (get_object_vars($sections) === [] || ! isset($sections->waterbody)) {
                throw new AiResponseRejected(AiRejectionReason::Facts);
            }
            $facts = (object) ['schema' => 'daily-recommendation-facts/v1', 'waterbody_id' => $id, 'date' => $input->facts->date,
                'timezone' => $input->facts->timezone, 'period' => $input->facts->period, 'collected_at' => $input->facts->collected_at,
                'location_role' => 'catalogue_waterbody_reference_not_angler_position', 'sections' => $sections, 'gaps' => $gaps];
            new FactSnapshot($facts, $now);
            $single = ['schema_version' => 'ai-input/v1', 'task_type' => 'DAILY_RECOMMENDATION', 'language' => $input->language,
                'facts' => $facts, 'relevant_history' => [], 'tackle' => [], 'constraints' => [], 'photos' => []];
            $result[$key] = ['waterbody_id' => $id, 'facts' => $facts, 'input_json' => json_encode($single, JSON_THROW_ON_ERROR)];
            $ids[] = $id;
        }
        if ($result === [] || array_diff(array_keys(get_object_vars($input->facts->sections)), $used) !== []) {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
        $this->candidates = $result;
    }
}
