<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Http;

use App\Modules\Ai\Application\Privacy\InputDisclosure;
use App\Shared\Contracts\Ai\AiCallFailure;
use App\Shared\Contracts\Ai\AiModelCall;
use App\Shared\Contracts\FishingHistory\ActiveFishingAdvice;
use JsonException;
use SensitiveParameter;
use stdClass;

/** Wire-format wrapper only. Changing this wrapper requires new adapter revisions. */
final class TransportPrompt
{
    private const array IMAGE_VERSIONS = [
        InputDisclosure::VISION_VERSION,
        InputDisclosure::FISH_VISION_VERSION,
        InputDisclosure::PLACE_PHOTO_VERSION,
        InputDisclosure::CASTING_PHOTO_VERSION,
        InputDisclosure::COVERAGE_PHOTO_VERSION,
        InputDisclosure::CONTEXT_PHOTO_VERSION,
    ];

    public static function instruction(#[SensitiveParameter] AiModelCall $call, string $provider): string
    {
        if ($call->configuration->provider !== $provider || $call->configuration->remoteModel === ''
            || $call->configuration->maxOutputTokens < 1 || $call->configuration->maxOutputTokens > $call->configuration->modelMaxOutputTokens
            || ! is_finite($call->timeoutSeconds) || $call->timeoutSeconds < 0.001 || $call->timeoutSeconds > 45
            || ! preg_match('/^[a-f0-9]{64}$/D', $call->idempotencyKey)
            || ! hash_equals($call->configuration->instructionSha256, hash('sha256', $call->configuration->instruction))
            || strlen($call->inputJson) > 2 * 1024 * 1024 || strlen($call->outputSchema) > 2 * 1024 * 1024) {
            throw new AiCallFailure(allowFallback: false, dispatched: false);
        }
        try {
            $input = json_decode($call->inputJson, depth: 64, flags: JSON_THROW_ON_ERROR);
            $schema = json_decode($call->outputSchema, depth: 64, flags: JSON_THROW_ON_ERROR);
        } catch (JsonException) {
            throw new AiCallFailure(allowFallback: false, dispatched: false);
        }
        if (! $input instanceof stdClass || ! in_array(($input->schema_version ?? null), [InputDisclosure::NO_BITE_VERSION, InputDisclosure::HISTORY_VERSION, InputDisclosure::VERSION, InputDisclosure::RANKING_VERSION, ...self::IMAGE_VERSIONS], true)
            || ($input->task_type ?? null) !== $call->configuration->task->value || ! $schema instanceof stdClass) {
            throw new AiCallFailure(allowFallback: false, dispatched: false);
        }
        if (in_array($input->schema_version, self::IMAGE_VERSIONS, true)) {
            try {
                $expected = \App\Modules\Ai\Application\Generation\VisionContracts::disclosure($call->configuration);
            } catch (\App\Shared\Contracts\Ai\AiUnavailable) {
                throw new AiCallFailure(allowFallback: false, dispatched: false);
            }
            if ($expected !== $input->schema_version
                || ! is_array($input->photos ?? null) || count($input->photos) > 1
                || count($input->photos) !== count($call->images)
                || ($input->photos === [] && $input->schema_version !== InputDisclosure::CONTEXT_PHOTO_VERSION)) {
                throw new AiCallFailure(allowFallback: false, dispatched: false);
            }
            $allowed = ['schema_version','task_type','language','photos'];
            if (in_array($input->schema_version, [InputDisclosure::PLACE_PHOTO_VERSION, InputDisclosure::CASTING_PHOTO_VERSION, InputDisclosure::COVERAGE_PHOTO_VERSION, InputDisclosure::CONTEXT_PHOTO_VERSION], true)) {
                $allowed[] = 'grid';
                $allowed[] = 'facts';
                if (($input->grid ?? null) !== 'frame-grid-3x3/v1' || ! ($input->facts ?? null) instanceof stdClass) {
                    throw new AiCallFailure(allowFallback: false, dispatched: false);
                }
                self::photoFacts($input->facts, $input->schema_version === InputDisclosure::CONTEXT_PHOTO_VERSION);
            }
            if (in_array($input->schema_version, [InputDisclosure::CASTING_PHOTO_VERSION, InputDisclosure::COVERAGE_PHOTO_VERSION, InputDisclosure::CONTEXT_PHOTO_VERSION], true)) {
                $allowed = [...$allowed, 'casting_method', 'target_species', 'casting_candidates'];
                self::castingFacts($input);
            }
            if ($input->schema_version === InputDisclosure::CONTEXT_PHOTO_VERSION) {
                if (property_exists($input, 'frame_water_points')) {
                    $allowed[] = 'frame_water_points';
                    self::frameWaterPoints($input);
                }
                $allowed[] = 'activity';
                self::photoActivity($input->activity ?? null);
                if (property_exists($input, 'tackle')) {
                    $allowed[] = 'tackle';
                    self::photoTackle($input->tackle);
                }
            }
            if ($input->schema_version === InputDisclosure::FISH_VISION_VERSION) {
                $allowed[] = 'reference';
                if (!property_exists($input, 'reference')) {
                    throw new AiCallFailure(allowFallback: false, dispatched: false);
                }
                $reference = $input->reference;
                if ($reference !== null) {
                    if (!$reference instanceof stdClass) {
                        throw new AiCallFailure(allowFallback: false, dispatched: false);
                    }
                    $referenceKeys = array_keys(get_object_vars($reference));
                    sort($referenceKeys);
                    if ($referenceKeys !== ['description','length_m'] || !is_string($reference->description) || trim($reference->description) === '' || mb_strlen($reference->description) > 255 || (!is_int($reference->length_m) && !is_float($reference->length_m)) || !is_finite((float) $reference->length_m) || $reference->length_m <= 0) {
                        throw new AiCallFailure(allowFallback: false, dispatched: false);
                    }
                }
            }
            $inputKeys = array_keys(get_object_vars($input));
            sort($inputKeys);
            sort($allowed);
            if ($inputKeys !== $allowed || !in_array($input->language ?? null, ['en','de','ru','uk'], true)) {
                throw new AiCallFailure(allowFallback: false, dispatched: false);
            }
            $photos = $input->photos;
            if (!is_array($photos)) {
                throw new AiCallFailure(allowFallback: false, dispatched: false);
            }
            if ($photos !== []) {
                $descriptor = $photos[0];
                if (! $descriptor instanceof stdClass || ($descriptor->id ?? null) !== 'photo_1' || ($descriptor->media_type ?? null) !== $call->images[0]->projection->mime) {
                    throw new AiCallFailure(allowFallback: false, dispatched: false);
                }
                $keys = array_keys(get_object_vars($descriptor));
                sort($keys);
                if ($keys !== ['id', 'media_type']) {
                    throw new AiCallFailure(allowFallback: false, dispatched: false);
                }
            }
        }
        if ($call->images !== []) {
            if (!in_array($input->schema_version, self::IMAGE_VERSIONS, true) || ! $call->configuration->acceptsImages) {
                throw new AiCallFailure(allowFallback: false, dispatched: false);
            }
            foreach ($call->images as $image) {
                if ($image->id !== 'photo_1') {
                    throw new AiCallFailure(allowFallback: false, dispatched: false);
                }
                $photo = $image->projection;
                $info = @getimagesizefromstring($photo->bytes);
                if ($photo->bytes === '' || strlen($photo->bytes) > 8388608 || ! hash_equals($photo->sha256, hash('sha256', $photo->bytes)) || ! in_array($photo->mime, ['image/jpeg', 'image/webp'], true) || $info === false || $info['mime'] !== $photo->mime || $info[0] !== $photo->width || $info[1] !== $photo->height || min($photo->width, $photo->height) < 1 || max($photo->width, $photo->height) > 1024) {
                    throw new AiCallFailure(allowFallback: false, dispatched: false);
                }
            }
        } elseif ($input->schema_version !== InputDisclosure::CONTEXT_PHOTO_VERSION && in_array($input->schema_version, self::IMAGE_VERSIONS, true)) {
            throw new AiCallFailure(allowFallback: false, dispatched: false);
        }
        if (($call->configuration->inputContractVersion === \App\Shared\Contracts\FishingHistory\PersonalHistory::INPUT_VERSION) !== ($input->schema_version === InputDisclosure::HISTORY_VERSION)) {
            throw new AiCallFailure(allowFallback: false, dispatched: false);
        }
        if (($call->configuration->inputContractVersion === ActiveFishingAdvice::INPUT) !== ($input->schema_version === InputDisclosure::NO_BITE_VERSION)) {
            throw new AiCallFailure(allowFallback: false, dispatched: false);
        }
        $noBiteInstruction = '';
        if ($input->schema_version === InputDisclosure::NO_BITE_VERSION) {
            if ($call->configuration->task !== \App\Shared\Contracts\Ai\AiTaskType::NoBiteAnalysis) {
                throw new AiCallFailure(allowFallback: false, dispatched: false);
            }
            $noBiteInstruction = "\nSuggest alternatives on the same waterbody using only known facts and available tackle. "
                . 'Counts describe registered marks, not verified real bites or catches. Missing marks do not prove no fish were caught. '
                . 'Which tactics were applied is unknown; never claim a previous suggestion was tried or failed. '
                . 'Do not invent positions, depths, casting distances, legal permission or local species. If context is missing, state that limitation. '
                . 'Do not blindly repeat a tactic known from registered context without a reason based on changed conditions.';
        }
        $historyInstruction = '';
        if ($input->schema_version === InputDisclosure::HISTORY_VERSION) {
            if ($call->configuration->inputContractVersion !== \App\Shared\Contracts\FishingHistory\PersonalHistory::INPUT_VERSION
                || $call->configuration->task !== \App\Shared\Contracts\Ai\AiTaskType::DailyRecommendation) {
                throw new AiCallFailure(allowFallback: false, dispatched: false);
            }
            $historyInstruction = "\nUse the compact personal history to adapt advice, including negative experience. "
                . 'negative_experience means no catch photo was recorded; it does not prove zero catch or that any advice was tried. '
                . 'has_catch_photo does not prove the tactic caused success. Keep recorded quantities and unknowns unchanged. '
                . 'Saved conditions are historical forecasts, not measurements. Missing context is unknown. '
                . 'Avoid blindly repeating negatively associated tactics; do not claim causation or guaranteed success.';
        }
        $targetInstruction = in_array($input->schema_version, [InputDisclosure::NO_BITE_VERSION, InputDisclosure::CONTEXT_PHOTO_VERSION], true)
            ? "\nWhen the session gives target_species, keep every recommendation and casting-point tactic focused on that species. Do not substitute species with a higher bite index. If there is limited evidence for the target, state the uncertainty and give a conditional tactic for that target."
            : '';
        $frameInstruction = property_exists($input, 'frame_water_points')
            ? "\nFor frame_priorities, use only exact [x, y] pairs in frame_water_points. They are allowed points on visible water in this exact image, normalized from the top left. Copy both coordinates as given and use the matching 3x3 cell. Choose a different allowed point well apart for the alternative only if its visible surroundings support a distinct tactic. Do not move a point toward shore or infer depth at a point from the photo. If the list is empty or none fits, return empty frame_priorities and give useful general fishing advice from the available facts."
            : '';
        return $call->configuration->instruction . $frameInstruction . $historyInstruction . $noBiteInstruction . $targetInstruction . "\n\nReturn exactly one JSON object conforming to the following JSON Schema. Do not use Markdown fences.\n" . $call->outputSchema;
    }

    private static function frameWaterPoints(stdClass $input): void
    {
        $points = $input->frame_water_points;
        if ($input->photos === [] || $input->casting_candidates !== [] || ! is_array($points) || count($points) > 27) {
            throw new AiCallFailure(allowFallback: false, dispatched: false);
        }
        foreach ($points as $point) {
            if (! is_array($point) || count($point) !== 2
                || array_filter($point, static fn(mixed $value): bool
                    => (! is_int($value) && ! is_float($value)) || ! is_finite((float) $value) || $value < 0.02 || $value > 0.98) !== []) {
                throw new AiCallFailure(allowFallback: false, dispatched: false);
            }
        }
    }

    private static function castingFacts(stdClass $input): void
    {
        $candidates = $input->casting_candidates ?? null;
        $target = $input->target_species ?? null;
        $method = $input->casting_method ?? null;
        if (! is_array($candidates) || count($candidates) > 16
            || ($target !== null && (! is_string($target) || preg_match('/^[A-Z][a-z]{1,40} [a-z]{1,40}$/D', $target) !== 1))
            || ($candidates !== [] && ! in_array($method, ['float', 'fly', 'spinning', 'feeder', 'carp'], true))
            || ($candidates === [] && ($target !== null || $method !== null))) {
            throw new AiCallFailure(allowFallback: false, dispatched: false);
        }
        foreach ($candidates as $i => $candidate) {
            if (! $candidate instanceof stdClass || ($candidate->id ?? null) !== 'zone_' . ($i + 1)) {
                throw new AiCallFailure(allowFallback: false, dispatched: false);
            }
            $keys = array_keys(get_object_vars($candidate));
            sort($keys);
            $fields = ['depth_max_m', 'depth_min_m', 'distance_max_m', 'distance_min_m', 'id'];
            if (in_array($input->schema_version, [InputDisclosure::COVERAGE_PHOTO_VERSION, InputDisclosure::CONTEXT_PHOTO_VERSION], true)
                && property_exists($candidate, 'partial_depth_coverage')) {
                if (! is_bool($candidate->partial_depth_coverage)) {
                    throw new AiCallFailure(allowFallback: false, dispatched: false);
                }
                $fields[] = 'partial_depth_coverage';
            }
            if ($keys !== [...$fields, 'polygon', 'quality']
                || ! is_array($candidate->polygon) || count($candidate->polygon) !== 4) {
                throw new AiCallFailure(allowFallback: false, dispatched: false);
            }
            foreach (['depth_min_m', 'distance_max_m', 'distance_min_m', 'quality'] as $field) {
                if (!is_int($candidate->{$field}) && !is_float($candidate->{$field})) {
                    throw new AiCallFailure(allowFallback: false, dispatched: false);
                }
            }
            if ($candidate->depth_max_m !== null && ! is_int($candidate->depth_max_m) && ! is_float($candidate->depth_max_m)) {
                throw new AiCallFailure(allowFallback: false, dispatched: false);
            }
            foreach ($candidate->polygon as $point) {
                if (! is_array($point) || count($point) !== 2 || array_filter($point, static fn(mixed $coordinate): bool
                    => (!is_int($coordinate) && !is_float($coordinate)) || $coordinate < 0 || $coordinate > 1) !== []) {
                    throw new AiCallFailure(allowFallback: false, dispatched: false);
                }
            }
        }
    }
    private static function photoFacts(stdClass $facts, bool $withContext): void
    {
        $keys = array_keys(get_object_vars($facts));
        sort($keys);
        if ($keys !== ['collected_at', 'gaps', 'sections']
            || ! is_string($facts->collected_at) || ! \Opis\JsonSchema\Formats\DateTimeFormats::dateTime($facts->collected_at)
            || ! $facts->sections instanceof stdClass || ! is_array($facts->gaps)) {
            throw new AiCallFailure(allowFallback: false, dispatched: false);
        }
        $sessionSections = ['session', 'tackle', 'weather', 'astronomy', 'weather_alerts', 'local_depth'];
        $sections = $withContext ? ['waterbody', 'depths', 'species', ...$sessionSections] : ['waterbody', 'depths'];
        foreach ($facts->gaps as $gap) {
            if (! is_string($gap) || ! in_array($gap, $sections, true)) {
                throw new AiCallFailure(allowFallback: false, dispatched: false);
            }
        }
        foreach (get_object_vars($facts->sections) as $name => $section) {
            if (! in_array($name, $sections, true) || ! $section instanceof stdClass) {
                throw new AiCallFailure(allowFallback: false, dispatched: false);
            }
            $keys = array_keys(get_object_vars($section));
            sort($keys);
            if ($keys !== ['data', 'expires_at', 'reason', 'sources', 'stale', 'status']
                || ! in_array($section->status, ['available', 'partial', 'missing'], true) || ! is_bool($section->stale)
                || ! in_array($section->reason, [null, 'data_unavailable', 'partial_data'], true)
                || ! is_array($section->sources) || ! self::photoInstant($section->expires_at)) {
                throw new AiCallFailure(allowFallback: false, dispatched: false);
            }
            foreach ($section->sources as $source) {
                if (! $source instanceof stdClass || ! is_string($source->id ?? null)
                    || preg_match('/^source_[1-9][0-9]*$/D', $source->id) !== 1
                    || array_diff(array_keys(get_object_vars($source)), ['id', 'expires_at']) !== []
                    || (property_exists($source, 'expires_at') && ! self::photoInstant($source->expires_at))) {
                    throw new AiCallFailure(allowFallback: false, dispatched: false);
                }
            }
            if ($section->data === null) {
                continue;
            }
            if (! $section->data instanceof stdClass) {
                throw new AiCallFailure(allowFallback: false, dispatched: false);
            }
            if (in_array($name, $sessionSections, true)) {
                if (!(new InputDisclosure())->matchesPhotoContextSection($name, $section->data)) {
                    throw new AiCallFailure(allowFallback: false, dispatched: false);
                }
                continue;
            }
            if ($name === 'species') {
                self::photoSpecies($section->data);
                continue;
            }
            $allowed = $name === 'waterbody' ? ['country_code', 'kind', 'area_m2']
                : ['mode', 'mean_depth_m', 'mean_depth_status', 'deepest_measured_class_m', 'spatial_zones_included'];
            if ($withContext && $name === 'waterbody') {
                $allowed = [...$allowed, 'name', 'catalogue_latitude', 'catalogue_longitude'];
            }
            foreach (get_object_vars($section->data) as $key => $value) {
                if (! in_array($key, $allowed, true)) {
                    throw new AiCallFailure(allowFallback: false, dispatched: false);
                }
                if ($value === null) {
                    continue;
                }
                $valid = match ($key) {
                    'name' => is_string($value) && mb_strlen($value) <= 160 && preg_match('/^[^\p{C}]+$/uD', $value) === 1,
                    'catalogue_latitude', 'catalogue_longitude' => (is_int($value) || is_float($value))
                        && is_finite((float) $value) && abs($value) <= ($key === 'catalogue_latitude' ? 90 : 180)
                        && (float) $value === round($value, 1),
                    'country_code' => is_string($value) && preg_match('/^[A-Z]{2}$/D', $value) === 1,
                    'kind' => in_array($value, ['lake', 'river', 'reservoir', 'regulated_lake', 'pond', 'canal', 'unknown'], true),
                    'mode' => in_array($value, ['A', 'B', 'C'], true),
                    'mean_depth_status' => in_array($value, ['reported', 'modelled', 'unknown'], true),
                    'spatial_zones_included' => is_bool($value),
                    default => (is_int($value) || is_float($value)) && is_finite((float) $value),
                };
                if (! $valid) {
                    throw new AiCallFailure(allowFallback: false, dispatched: false);
                }
            }
        }
    }

    private static function photoTackle(mixed $tackle): void
    {
        if (! is_array($tackle) || ! array_is_list($tackle) || count($tackle) > 1000) {
            throw new AiCallFailure(allowFallback: false, dispatched: false);
        }
        foreach ($tackle as $i => $item) {
            if (! $item instanceof stdClass || ($item->id ?? null) !== 'tackle_' . ($i + 1)
                || array_diff(array_keys(get_object_vars($item)), ['id', 'data']) !== []
                || !($item->data ?? null) instanceof stdClass
                || !(new InputDisclosure())->matchesPhotoTackle($item->data)) {
                throw new AiCallFailure(allowFallback: false, dispatched: false);
            }
        }
    }

    private static function photoActivity(mixed $activity): void
    {
        if (! is_array($activity) || ! array_is_list($activity) || count($activity) > 5) {
            throw new AiCallFailure(allowFallback: false, dispatched: false);
        }
        $seen = [];
        foreach ($activity as $entry) {
            if (! $entry instanceof stdClass || array_diff(array_keys(get_object_vars($entry)), ['species', 'index', 'regional', 'physiology']) !== []
                || ! is_string($entry->species ?? null) || preg_match('/^[A-Z][a-z]{1,40} [a-z]{1,40}$/D', $entry->species) !== 1
                || isset($seen[$entry->species]) || ! is_bool($entry->regional ?? null)) {
                throw new AiCallFailure(allowFallback: false, dispatched: false);
            }
            $index = $entry->index ?? null;
            if ((! is_int($index) && ! is_float($index)) || ! is_finite((float) $index) || $index < 0 || $index > 100) {
                throw new AiCallFailure(allowFallback: false, dispatched: false);
            }
            if (property_exists($entry, 'physiology')) {
                if (! $entry->physiology instanceof stdClass) {
                    throw new AiCallFailure(allowFallback: false, dispatched: false);
                }
                foreach (get_object_vars($entry->physiology) as $component => $value) {
                    if (! in_array($component, ActiveFishingAdvice::PHYSIOLOGY_COMPONENTS, true)
                        || (! is_int($value) && ! is_float($value))
                        || ! is_finite((float) $value) || $value < 0 || $value > 1) {
                        throw new AiCallFailure(allowFallback: false, dispatched: false);
                    }
                }
            }
            $seen[$entry->species] = true;
        }
    }

    private static function photoSpecies(stdClass $data): void
    {
        if (array_diff(array_keys(get_object_vars($data)), ['status', 'species', 'basin_species', 'truncated', 'checked_at']) !== []
            || ! in_array($data->status ?? null, ['observed', 'unknown'], true)
            || ! is_bool($data->truncated ?? null) || ! self::photoInstant($data->checked_at ?? null)) {
            throw new AiCallFailure(allowFallback: false, dispatched: false);
        }
        foreach (['species', 'basin_species'] as $key) {
            $entries = $data->{$key} ?? [];
            if (! is_array($entries) || ! array_is_list($entries) || count($entries) > 12) {
                throw new AiCallFailure(allowFallback: false, dispatched: false);
            }
            $allowed = $key === 'species' ? ['scientific_name', 'habitat'] : ['scientific_name', 'habitat', 'presence_scope'];
            foreach ($entries as $entry) {
                if (! $entry instanceof stdClass || array_diff(array_keys(get_object_vars($entry)), $allowed) !== []
                    || ! is_string($entry->scientific_name ?? null) || preg_match('/^[A-Z][a-z]{1,40} [a-z]{1,40}$/D', $entry->scientific_name) !== 1
                    || ($key === 'basin_species' && ! in_array($entry->presence_scope ?? null, ['basin_context', 'river_context'], true))) {
                    throw new AiCallFailure(allowFallback: false, dispatched: false);
                }
                if (property_exists($entry, 'habitat')
                    && (! $entry->habitat instanceof stdClass
                        || array_diff(array_keys(get_object_vars($entry->habitat)), ['freshwater', 'lakes', 'streams']) !== []
                        || array_filter(get_object_vars($entry->habitat), static fn(mixed $value): bool => ! is_bool($value)) !== [])) {
                    throw new AiCallFailure(allowFallback: false, dispatched: false);
                }
            }
        }
    }

    private static function photoInstant(mixed $value): bool
    {
        return $value === null || (is_string($value) && \Opis\JsonSchema\Formats\DateTimeFormats::dateTime($value));
    }
}
