<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\Cache;

use App\Shared\Contracts\Ai\AiTaskConfiguration;
use App\Shared\Contracts\Ai\AiTaskType;
use DateTimeImmutable;
use InvalidArgumentException;
use stdClass;

/** Semantic weather identity; download timestamps do not describe weather changes. */
final readonly class DailyCacheIdentity
{
    public string $digest;
    public ?DateTimeImmutable $weatherExpiresAt;

    public function __construct(AiTaskConfiguration $configuration, string $userId, stdClass $input, ?SelectedFishingPoint $point)
    {
        $original = self::object($input->facts);
        if ($configuration->task !== AiTaskType::DailyRecommendation || $original->schema !== 'daily-recommendation-facts/v1') {
            throw new InvalidArgumentException('Daily recommendation input required.');
        }
        // Work on a detached tree: fingerprinting must never change evidence sent to validation.
        $facts = self::object(json_decode(json_encode($original, JSON_THROW_ON_ERROR), flags: JSON_THROW_ON_ERROR));
        unset($facts->collected_at);
        if (! is_array($facts->gaps)) {
            throw new InvalidArgumentException('Invalid daily gaps.');
        }
        sort($facts->gaps);
        foreach (get_object_vars(self::object($facts->sections)) as $name => $section) {
            $section = self::object($section);
            foreach (self::objects($section->sources) as $source) {
                unset($source->updated_at, $source->expires_at);
            }
            unset($section->expires_at, $section->stale);
            if ($name === 'weather_alerts' && $section->data instanceof stdClass) {
                foreach (self::objects($section->data->alerts ?? []) as $alert) {
                    unset($alert->sent);
                }
            }
            if ($name === 'weather' && $section->data instanceof stdClass) {
                unset($section->data->pressure_change_at);
                foreach (self::objects($section->data->hours ?? []) as $hour) {
                    unset($hour->kind, $hour->sources, $hour->spread);
                }
                if (is_array($section->data->hours ?? null)) {
                    $hours = self::objects($section->data->hours);
                    usort($hours, static fn(stdClass $a, stdClass $b): int => strcmp(self::text($a->time), self::text($b->time)));
                    $section->data->hours = $hours;
                }
            }
        }
        $weather = self::object($original->sections)->weather ?? null;
        $expiry = $weather instanceof stdClass && is_string($weather->expires_at ?? null) ? new DateTimeImmutable($weather->expires_at) : null;
        if ($weather instanceof stdClass) {
            foreach (self::objects($weather->sources) as $source) {
                if (! is_string($source->expires_at ?? null)) {
                    $expiry = null;
                    break;
                }
                $sourceExpiry = new DateTimeImmutable($source->expires_at);
                if ($expiry !== null && $sourceExpiry < $expiry) {
                    $expiry = $sourceExpiry;
                }
            }
        }
        $this->weatherExpiresAt = $expiry;
        $this->digest = hash('sha256', self::canonical((object) [
            'version' => 'daily-recommendation-cache/v1', 'owner' => strtolower($userId),
            'configuration' => $configuration, 'selected_point' => $point?->coordinates(),
            'language' => $input->language, 'facts' => $facts, 'relevant_history' => $input->relevant_history,
            'tackle' => $input->tackle, 'constraints' => $input->constraints, 'photos' => $input->photos,
        ]));
    }

    private static function text(mixed $value): string
    {
        if (! is_string($value)) {
            throw new InvalidArgumentException('Invalid forecast time.');
        }
        return $value;
    }

    private static function object(mixed $value): stdClass
    {
        if (! $value instanceof stdClass) {
            throw new InvalidArgumentException('Invalid daily facts object.');
        }
        return $value;
    }

    /** @return list<stdClass> */
    private static function objects(mixed $value): array
    {
        if (! is_array($value) || ! array_is_list($value)) {
            throw new InvalidArgumentException('Invalid daily facts list.');
        }
        return array_map(self::object(...), $value);
    }

    private static function canonical(mixed $value): string
    {
        if (is_object($value)) {
            $fields = get_object_vars($value);
            ksort($fields);
            return '{' . implode(',', array_map(static fn(string $key): string => json_encode($key, JSON_THROW_ON_ERROR) . ':' . self::canonical($fields[$key]), array_keys($fields))) . '}';
        }
        if (is_array($value)) {
            return '[' . implode(',', array_map(self::canonical(...), $value)) . ']';
        }
        return json_encode($value, JSON_THROW_ON_ERROR);
    }
}
