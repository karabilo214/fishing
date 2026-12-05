<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Validation;

use App\Shared\Contracts\Ai\AiRejectionReason;
use App\Shared\Contracts\Ai\AiResponseRejected;
use App\Shared\Contracts\Recommendation\DailyFactsRequest;
use DateTimeImmutable;
use InvalidArgumentException;
use Opis\JsonSchema\Formats\DateTimeFormats;
use stdClass;

/** Interprets structurally validated, server-collected provenance, never model-supplied evidence. */
final readonly class FactSnapshot
{
    public DateTimeImmutable $collectedAt;
    public ?string $waterbodyId;
    /** @var list<string> */
    public array $gaps;
    /** @var array<string, stdClass> */
    private array $sections;

    public function __construct(stdClass $facts, DateTimeImmutable $now)
    {
        $this->collectedAt = self::instant($facts->collected_at);
        $rawSections = $facts->sections;
        $declared = $facts->gaps;
        if ($this->collectedAt > $now || ! $rawSections instanceof stdClass || ! is_array($declared)) {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
        $this->waterbodyId = is_string($facts->waterbody_id ?? null) ? strtolower($facts->waterbody_id) : null;
        if ($facts->schema === 'daily-recommendation-facts/v1') {
            $this->dailyPeriod($facts);
        }
        $sections = [];
        $gaps = [];
        foreach (get_object_vars($rawSections) as $name => $section) {
            if (! is_string($name) || ! $section instanceof stdClass) {
                throw new AiResponseRejected(AiRejectionReason::Facts);
            }
            $expires = $section->expires_at === null ? null : self::instant($section->expires_at);
            if ($section->stale !== ($expires !== null && $expires <= $this->collectedAt)) {
                throw new AiResponseRejected(AiRejectionReason::Facts);
            }
            if ($section->status !== 'available' || $section->stale) {
                $gaps[] = $name;
            }
            foreach (self::sources($section) as $source) {
                if (isset($source->updated_at) && self::instant($source->updated_at) > $this->collectedAt) {
                    throw new AiResponseRejected(AiRejectionReason::Facts);
                }
                if (isset($source->expires_at)) {
                    self::instant($source->expires_at);
                }
            }
            $sections[$name] = $section;
        }
        sort($declared);
        sort($gaps);
        if ($declared !== $gaps) {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
        $this->gaps = $gaps;
        $this->sections = $sections;
    }

    /** @return list<string> */
    public function missingAt(DateTimeImmutable $now): array
    {
        $missing = $this->gaps;
        foreach ($this->sections as $name => $section) {
            if ($section->expires_at !== null && self::instant($section->expires_at) <= $now) {
                $missing[] = $name;
            }
        }
        $missing = array_values(array_unique($missing));
        sort($missing);
        return $missing;
    }

    public function sectionData(string $name): ?stdClass
    {
        $data = ($this->sections[$name] ?? null)?->data;
        return $data instanceof stdClass ? $data : null;
    }

    /**
     * A dependency is usable only if it contains sourced data and has not expired.
     * Null means unknown validity, never an invented TTL.
     * @param list<string> $sections
     */
    public function expiry(array $sections, DateTimeImmutable $now): ?DateTimeImmutable
    {
        $earliest = null;
        $unknown = false;
        foreach ($sections as $name) {
            $section = $this->sections[$name] ?? null;
            if ($section === null || $section->status === 'missing' || self::sources($section) === []) {
                throw new AiResponseRejected(AiRejectionReason::Source);
            }
            $dates = [$section->expires_at];
            foreach (self::sources($section) as $source) {
                if (property_exists($source, 'expires_at')) {
                    $dates[] = $source->expires_at;
                }
            }
            foreach ($dates as $date) {
                if ($date === null) {
                    $unknown = true;
                    continue;
                }
                $expiry = self::instant($date);
                if ($expiry <= $now) {
                    throw new AiResponseRejected(AiRejectionReason::Freshness);
                }
                $earliest = $earliest === null || $expiry < $earliest ? $expiry : $earliest;
            }
        }
        return $unknown ? null : $earliest;
    }

    /**
     * @param list<string> $sections
     * @return list<string>
     */
    public function sourceIds(array $sections): array
    {
        $ids = [];
        foreach ($sections as $name) {
            $section = $this->sections[$name] ?? null;
            if ($section === null || $section->status === 'missing') {
                throw new AiResponseRejected(AiRejectionReason::Source);
            }
            foreach (self::sources($section) as $source) {
                if (! is_string($source->id ?? null)) {
                    throw new AiResponseRejected(AiRejectionReason::Source);
                }
                $ids[] = $source->id;
            }
        }
        $ids = array_values(array_unique($ids));
        sort($ids);
        return $ids;
    }

    /**
     * Shared provider IDs may occur in several sections. All occurrences remain dependencies;
     * citing a fresh occurrence must not hide an expired occurrence under the same ID.
     * @param list<string> $ids
     * @return list<string>
     */
    public function sectionsForSources(array $ids): array
    {
        $matched = [];
        $found = [];
        foreach ($this->sections as $name => $section) {
            foreach (self::sources($section) as $source) {
                if (is_string($source->id ?? null) && in_array($source->id, $ids, true)) {
                    $matched[] = $name;
                    $found[] = $source->id;
                }
            }
        }
        if (array_diff($ids, $found) !== []) {
            throw new AiResponseRejected(AiRejectionReason::Source);
        }
        $matched = array_values(array_unique($matched));
        sort($matched);
        return $matched;
    }

    public function value(string $section, string $pointer): mixed
    {
        $record = $this->sections[$section] ?? null;
        if ($record === null || $record->status === 'missing') {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
        $value = $record->data;
        if ($pointer === '') {
            return $value;
        }
        if (! str_starts_with($pointer, '/')) {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
        foreach (explode('/', substr($pointer, 1)) as $token) {
            $key = str_replace(['~1', '~0'], ['/', '~'], $token);
            if ($value instanceof stdClass && property_exists($value, $key)) {
                $value = $value->{$key};
            } elseif (is_array($value) && preg_match('/^(?:0|[1-9][0-9]*)$/D', $key) && array_key_exists($key, $value)) {
                $value = $value[$key];
            } else {
                throw new AiResponseRejected(AiRejectionReason::Facts);
            }
        }
        return $value;
    }

    public static function instant(mixed $value): DateTimeImmutable
    {
        if (! is_string($value) || ! DateTimeFormats::dateTime($value) || ! preg_match('/(?:Z|[+-]\d\d:\d\d)$/iD', $value)) {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
        return new DateTimeImmutable($value);
    }

    /** @return list<stdClass> */
    private static function sources(stdClass $section): array
    {
        if (! is_array($section->sources)) {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
        $sources = [];
        foreach ($section->sources as $source) {
            if (! $source instanceof stdClass) {
                throw new AiResponseRejected(AiRejectionReason::Facts);
            }
            $sources[] = $source;
        }
        return $sources;
    }

    private function dailyPeriod(stdClass $facts): void
    {
        if ($this->waterbodyId === null || ! is_string($facts->date) || ! is_string($facts->timezone) || ! $facts->period instanceof stdClass) {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
        try {
            $request = new DailyFactsRequest($this->waterbodyId, $facts->date, $facts->timezone, $this->collectedAt);
        } catch (InvalidArgumentException) {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
        if ($request->start->format('U.u') !== self::instant($facts->period->start)->format('U.u') || $request->end->format('U.u') !== self::instant($facts->period->end_exclusive)->format('U.u')) {
            throw new AiResponseRejected(AiRejectionReason::Facts);
        }
    }
}
