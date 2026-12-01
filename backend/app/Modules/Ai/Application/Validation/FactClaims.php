<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Validation;

use App\Shared\Contracts\Ai\AiRegulationDecision;
use App\Shared\Contracts\Ai\AiRejectionReason;
use App\Shared\Contracts\Ai\AiResponseRejected;
use DateTimeImmutable;
use stdClass;

/** Checks declared factual assertions against exact server values; does not prove arbitrary prose. */
final readonly class FactClaims
{
    public function check(stdClass $output, FactSnapshot $facts, DateTimeImmutable $now, AiRegulationDecision $rules): void
    {
        $claims = [];
        foreach (ValidationValues::objects($output->fact_claims) as $claim) {
            $id = ValidationValues::text($claim->id);
            $section = ValidationValues::text($claim->section);
            if (isset($claims[$id])) {
                throw new AiResponseRejected(AiRejectionReason::Facts);
            }
            if ($section === 'regulations' && $rules === AiRegulationDecision::Unknown) {
                throw new AiResponseRejected(AiRejectionReason::Rules);
            }
            $facts->expiry([$section], $now);
            $sourceIds = ValidationValues::strings($claim->source_ids);
            if (array_diff($sourceIds, $facts->sourceIds([$section])) !== []
                || self::canonical($facts->value($section, ValidationValues::text($claim->path))) !== self::canonical($claim->value)) {
                throw new AiResponseRejected(AiRejectionReason::Facts);
            }
            $claims[$id] = $sourceIds;
        }
        $used = [];
        foreach (ValidationValues::objects($output->recommendations) as $recommendation) {
            $sources = ValidationValues::strings($recommendation->source_ids);
            foreach (ValidationValues::strings($recommendation->fact_claim_ids) as $id) {
                if (! isset($claims[$id]) || array_diff($claims[$id], $sources) !== []) {
                    throw new AiResponseRejected(AiRejectionReason::Facts);
                }
                $used[] = $id;
            }
        }
        if (array_diff(array_keys($claims), $used) !== []) {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
    }

    private static function canonical(mixed $value): string
    {
        return json_encode(self::ordered($value), JSON_THROW_ON_ERROR);
    }

    private static function ordered(mixed $value): mixed
    {
        if ($value instanceof stdClass) {
            $properties = get_object_vars($value);
            ksort($properties);
            return (object) array_map(self::ordered(...), $properties);
        }
        return is_array($value) ? array_map(self::ordered(...), $value) : $value;
    }
}
