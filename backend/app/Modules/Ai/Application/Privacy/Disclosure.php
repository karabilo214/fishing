<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Privacy;

use App\Shared\Contracts\Ai\AiRejectionReason;
use App\Shared\Contracts\Ai\AiResponseRejected;
use JsonException;
use stdClass;

/** Request-local source aliases; this object and its mapping never enter logs or accounting. */
final readonly class Disclosure
{
    /**
 * @param array<string, string> $sources
 * @param array<string,string> $tackle */
    public function __construct(public string $json, private array $sources, private stdClass $sections, private array $tackle = []) {}

    public function outputSchema(string $schema): string
    {
        if ($this->tackle === []) {
            return $schema;
        }
        /** @var stdClass&object{"$defs":stdClass&object{recommendation:stdClass&object{properties:stdClass&object{tackle_ids:stdClass&object{items:stdClass}}}}} $document */
        $document = json_decode($schema, flags: JSON_THROW_ON_ERROR);
        $document->{'$defs'}->recommendation->properties->tackle_ids->items = (object) ['type' => 'string', 'enum' => array_keys($this->tackle)];
        return json_encode($document, JSON_THROW_ON_ERROR);
    }

    public function restore(string $answer): string
    {
        if (strlen($answer) > 2 * 1024 * 1024) {
            throw new AiResponseRejected(AiRejectionReason::Structure);
        }
        try {
            $output = json_decode($answer, depth: 64, flags: JSON_THROW_ON_ERROR);
        } catch (JsonException) {
            throw new AiResponseRejected(AiRejectionReason::Structure);
        }
        if (! $output instanceof stdClass) {
            throw new AiResponseRejected(AiRejectionReason::Structure);
        }
        foreach (['recommendations', 'fact_claims'] as $field) {
            $records = $output->{$field} ?? [];
            if (! is_array($records)) {
                throw new AiResponseRejected(AiRejectionReason::Structure);
            }
            foreach ($records as $record) {
                if (! $record instanceof stdClass || ! is_array($record->source_ids ?? null)) {
                    throw new AiResponseRejected(AiRejectionReason::Structure);
                }
                $sourceIds = $record->source_ids;
                if ($field === 'fact_claims') {
                    $this->checkClaim($record);
                }
                $ids = [];
                foreach ($sourceIds as $id) {
                    if (! is_string($id) || ! isset($this->sources[$id])) {
                        throw new AiResponseRejected(AiRejectionReason::Source);
                    }
                    $ids[] = $this->sources[$id];
                }
                $record->source_ids = $ids;
                if ($field === 'recommendations' && is_array($record->tackle_ids ?? null)) {
                    $restored = [];
                    foreach ($record->tackle_ids as $id) {
                        if (! is_string($id) || ! isset($this->tackle[$id])) {
                            throw new AiResponseRejected(AiRejectionReason::ObjectAccess);
                        }
                        $restored[] = $this->tackle[$id];
                    }
                    $record->tackle_ids = $restored;
                }
            }
        }
        return json_encode($output, JSON_THROW_ON_ERROR);
    }

    private function checkClaim(stdClass $claim): void
    {
        if (! is_string($claim->section ?? null) || ! is_string($claim->path ?? null) || ! str_starts_with($claim->path, '/')) {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
        $section = $this->sections->{$claim->section} ?? null;
        if (! is_array($section)) {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
        $value = $section['data'];
        foreach (explode('/', substr($claim->path, 1)) as $token) {
            $key = str_replace(['~1', '~0'], ['/', '~'], $token);
            if ($value instanceof stdClass && property_exists($value, $key)) {
                $value = $value->{$key};
            } elseif (is_array($value) && preg_match('/^(?:0|[1-9][0-9]*)$/D', $key) && array_key_exists($key, $value)) {
                $value = $value[$key];
            } else {
                throw new AiResponseRejected(AiRejectionReason::Facts);
            }
        }
        // V1 declarations cite individual disclosed leaves, not original objects with hidden metadata.
        if (is_array($value) || is_object($value) || ! property_exists($claim, 'value')
            || json_encode($value, JSON_THROW_ON_ERROR) !== json_encode($claim->value, JSON_THROW_ON_ERROR)) {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
    }

}
