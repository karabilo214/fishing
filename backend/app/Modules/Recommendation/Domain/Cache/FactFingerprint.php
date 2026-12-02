<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Domain\Cache;

use InvalidArgumentException;
use stdClass;

/** Immutable semantic copy, shared by daily and multi-waterbody caches. */
final class FactFingerprint
{
    public static function normalize(stdClass $original): stdClass
    {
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
            $base = preg_replace('/^candidate_[1-9][0-9]*_/', '', $name);
            if ($base === 'weather_alerts' && $section->data instanceof stdClass) {
                foreach (self::objects($section->data->alerts ?? []) as $alert) {
                    unset($alert->sent);
                }
            }
            if ($base === 'weather' && $section->data instanceof stdClass) {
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
        return $facts;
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

}
