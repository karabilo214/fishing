<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Application\Ranking;

use App\Shared\Contracts\Ai\AiUnavailable;
use App\Shared\Contracts\Ai\CheckedAiAnswer;

final class WaterbodyRankingDelivery
{
    /** @return array<string, mixed> */
    public static function result(CheckedAiAnswer $checked, string $version, bool $cached, string $inputJson): array
    {
        $input = json_decode($inputJson, true, flags: JSON_THROW_ON_ERROR);
        $answer = json_decode($checked->json(), true, flags: JSON_THROW_ON_ERROR);
        if (! is_array($input) || ! is_array($input['candidates'] ?? null) || ! is_array($answer)) {
            throw new AiUnavailable();
        }
        $mapping = [];
        foreach ($input['candidates'] as $candidate) {
            if (! is_array($candidate) || ! is_string($candidate['id'] ?? null) || ! is_string($candidate['waterbody_id'] ?? null)) {
                throw new AiUnavailable();
            }
            $mapping[$candidate['id']] = $candidate['waterbody_id'];
        }
        $lists = [];
        foreach (['recommendations', 'excluded'] as $field) {
            if (! is_array($answer[$field] ?? null)) {
                throw new AiUnavailable();
            }
            $lists[$field] = [];
            foreach ($answer[$field] as $entry) {
                if (! is_array($entry) || ! is_string($entry['id'] ?? null) || ! isset($mapping[$entry['id']], $checked->objectRegulations[$entry['id']])) {
                    throw new AiUnavailable();
                }
                $lists[$field][] = [...$entry, 'waterbody_id' => $mapping[$entry['id']], 'regulations' => $checked->objectRegulations[$entry['id']]->value];
            }
        }
        return ['sources' => self::sources($input, $answer), 'ranking' => $lists['recommendations'], 'excluded' => $lists['excluded'],
            'fact_claims' => $answer['fact_claims'], 'status' => $answer['status'], 'data_quality' => $answer['data_quality'],
            'missing_data' => $answer['missing_data'], 'valid_until' => $answer['valid_until'], 'task_version' => $version,
            'cached' => $cached, 'checked_at' => $checked->checkedAt, 'warnings' => $checked->warnings];
    }

    /** @param array<mixed> $input
     * @param array<mixed> $answer
     * @return list<array<string, string|int|float|bool|null>>
     */
    private static function sources(array $input, array $answer): array
    {
        $used = [];
        foreach (['recommendations', 'fact_claims'] as $field) {
            $records = $answer[$field] ?? null;
            if (! is_array($records)) {
                throw new AiUnavailable();
            }
            foreach ($records as $record) {
                if (! is_array($record) || ! is_array($record['source_ids'] ?? null)) {
                    throw new AiUnavailable();
                }
                foreach ($record['source_ids'] as $id) {
                    if (is_string($id)) {
                        $used[$id] = true;
                    }
                }
            }
        }
        $facts = $input['facts'] ?? null;
        if (! is_array($facts) || ! is_array($facts['sections'] ?? null)) {
            throw new AiUnavailable();
        }
        $sources = [];
        foreach ($facts['sections'] as $section) {
            if (! is_array($section) || ! is_array($section['sources'] ?? null)) {
                throw new AiUnavailable();
            }
            foreach ($section['sources'] as $source) {
                if (! is_array($source) || ! is_string($source['id'] ?? null) || ! isset($used[$source['id']])) {
                    continue;
                }
                $item = [];
                foreach (['id', 'origin_id', 'licence', 'attribution', 'record_id', 'updated_at', 'expires_at'] as $field) {
                    if (array_key_exists($field, $source) && (is_scalar($source[$field]) || $source[$field] === null)) {
                        $item[$field] = $source[$field];
                    }
                }
                $sources[$source['id']] = $item;
            }
        }
        return array_values($sources);
    }

}
