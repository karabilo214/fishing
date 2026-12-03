<?php

declare(strict_types=1);

namespace App\Modules\Catalogues\Domain;

use Illuminate\Validation\ValidationException;
use LogicException;

final class EditorialPayloads
{
    public const array LANGUAGES = ['en','de','ru','uk'];
    public const array CATEGORIES = ['rods','reels','lines','lures','hooks','rigs','other'];
    /** @param array<string,mixed> $payload */
    public static function validate(string $kind, array $payload, bool $publish = false): void
    {
        if ($kind === 'species') {
            self::keys($payload, ['names','notes']);
            foreach (['names','notes'] as $field) {
                $map = self::object($payload[$field]);
                self::keys($map, self::LANGUAGES);
                foreach ($map as $value) {
                    if ($value === null) {
                        continue;
                    }if ($field === 'notes') {
                        self::text($value, 10000);
                    } else {
                        if (!is_array($value) || !array_is_list($value)) {
                            self::bad();
                        }foreach ($value as $name) {
                            self::text($name, 255);
                        }
                    }
                }
            }
        } elseif ($kind === 'tackle_categories') {
            self::keys($payload, ['categories']);
            $seen = [];
            $positions = [];
            if (!is_array($payload['categories']) || !array_is_list($payload['categories']) || count($payload['categories']) !== 7) {
                self::bad();
            }
            foreach ($payload['categories'] as $raw) {
                $category = self::object($raw);
                self::keys($category, ['id','labels','position']);
                if (!is_string($category['id']) || !in_array($category['id'], self::CATEGORIES, true) || isset($seen[$category['id']]) || !is_int($category['position']) || $category['position'] < 0 || $category['position'] > 6 || isset($positions[$category['position']])) {
                    self::bad();
                }$seen[$category['id']] = true;
                $positions[$category['position']] = true;
                $labels = self::object($category['labels']);
                self::keys($labels, self::LANGUAGES);
                foreach ($labels as $label) {
                    self::text($label, 255);
                }
            }
        } elseif ($kind === 'measurement_model') {
            self::keys($payload, ['species_id','a','b','source_length_unit','source_mass_unit','length_type','length_min','length_max','context','citation']);
            foreach (['a','b','length_min','length_max'] as $field) {
                if ($payload[$field] !== null) {
                    self::number($payload[$field]);
                }
            }
            if ($payload['species_id'] !== null && (!is_string($payload['species_id']) || !\Illuminate\Support\Str::isUuid($payload['species_id']))) {
                self::bad();
            }
            foreach (['source_length_unit' => ['cm','m'],'source_mass_unit' => ['g','kg'],'length_type' => ['TL','FL','SL']] as $field => $values) {
                if ($payload[$field] !== null && !in_array($payload[$field], $values, true)) {
                    self::bad();
                }
            }
            $context = self::object($payload['context']);
            self::keys($context, ['country_code','region','stock_code','sex','life_stage','year_start','year_end','method','sample_size']);
            foreach ($context as $key => $value) {
                if ($value === null) {
                    continue;
                }if (in_array($key, ['year_start','year_end','sample_size'], true)) {
                    if (!is_int($value) || $value < 0) {
                        self::bad();
                    }
                } else {
                    self::text($value, 1000);
                }
            }
            if ($context['year_start'] !== null && $context['year_end'] !== null && $context['year_start'] > $context['year_end']) {
                self::bad();
            }
            $citation = self::object($payload['citation']);
            self::keys($citation, ['text','url','reference_id','provider','snapshot','record_id','sha256','licence','attribution']);
            foreach ($citation as $value) {
                if ($value !== null) {
                    self::text($value, 10000);
                }
            }
            if ($citation['sha256'] !== null && (!is_string($citation['sha256']) || preg_match('/^[a-f0-9]{64}$/D', $citation['sha256']) !== 1)) {
                self::bad();
            }
            if ($citation['url'] !== null && (!is_string($citation['url']) || !filter_var($citation['url'], FILTER_VALIDATE_URL) || strtolower((string) parse_url($citation['url'], PHP_URL_SCHEME)) !== 'https' || parse_url($citation['url'], PHP_URL_USER) !== null || parse_url($citation['url'], PHP_URL_PASS) !== null)) {
                self::bad();
            }
            if ($publish) {
                foreach (['species_id','a','b','source_length_unit','source_mass_unit','length_type','length_min','length_max'] as $field) {
                    if ($payload[$field] === null) {
                        self::bad();
                    }
                }if ($citation['text'] === null) {
                    self::bad();
                }if (self::number($payload['a']) <= 0 || self::number($payload['length_min']) <= 0 || self::number($payload['length_max']) < self::number($payload['length_min'])) {
                    self::bad();
                }self::normalize($payload);
            }
        } else {
            self::bad();
        }
    }
    /** @param array<string,mixed> $payload
     * @return array<string,string> */
    public static function normalize(array $payload): array
    {
        $a = self::number($payload['a']);
        $b = self::number($payload['b']);
        $scale = $payload['source_length_unit'] === 'cm' ? 100.0 : 1.0;
        $mass = $payload['source_mass_unit'] === 'g' ? 0.001 : 1.0;
        $normalized = $a * ($scale ** $b) * $mass;
        $min = self::number($payload['length_min']) / $scale;
        $max = self::number($payload['length_max']) / $scale;
        if (!is_finite($normalized) || $normalized <= 0 || !is_finite($min) || !is_finite($max) || $min <= 0 || $max <= 0) {
            self::bad();
        }
        return ['formula' => 'mass_kg = a * length_m ** b','a_kg_m_power' => json_encode($normalized, JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION),'b' => is_string($payload['b']) ? $payload['b'] : throw new LogicException('Invalid normalized model.'),'length_min_m' => json_encode($min, JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION),'length_max_m' => json_encode($max, JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION),'method' => 'ieee754-double-source-units-to-si/v1','precision' => 'derived_double_approximation'];
    }
    public static function number(mixed $value): float
    {
        if (!is_string($value) || strlen($value) > 100 || !is_numeric($value) || !is_finite((float) $value)) {
            self::bad();
        }return (float) $value;
    }
    /**
     * @return array<string,mixed> */
    public static function object(mixed $value): array
    {
        if (!is_array($value) || array_is_list($value) && $value !== []) {
            self::bad();
        }/** @var array<string,mixed> $value */return $value;
    }
    /** @param array<string,mixed> $value
     * @param list<string> $keys */
    public static function keys(array $value, array $keys): void
    {
        $actual = array_keys($value);
        sort($actual);
        sort($keys);
        if ($actual !== $keys) {
            self::bad();
        }
    }
    public static function text(mixed $value, int $max): void
    {
        if (!is_string($value) || trim($value) === '' || mb_strlen($value) > $max || str_contains($value, "\0") || !mb_check_encoding($value, 'UTF-8')) {
            self::bad();
        }
    }
    public static function bad(): never
    {
        throw ValidationException::withMessages(['payload' => ['Invalid or incomplete catalogue payload.']]);
    }
}
