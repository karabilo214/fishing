<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Privacy;

use App\Shared\Contracts\Ai\AiDisclosureUnavailable;
use App\Shared\Contracts\Ai\AiTaskType;
use App\Shared\Contracts\FishingHistory\ActiveFishingAdvice;
use Opis\JsonSchema\Formats\DateTimeFormats;
use SensitiveParameter;
use stdClass;

/** Positive field selection. Never recursively forward arbitrary input objects or user prose. */
final readonly class InputDisclosure
{
    public const string NO_BITE_VERSION = ActiveFishingAdvice::DISCLOSURE;
    public const string HISTORY_VERSION = \App\Shared\Contracts\FishingHistory\PersonalHistory::DISCLOSURE_VERSION;
    public const string PLACE_PHOTO_VERSION = 'ai-place-photo-disclosure/v1';
    public const string CASTING_PHOTO_VERSION = 'ai-place-photo-disclosure/v2';
    public const string COVERAGE_PHOTO_VERSION = 'ai-place-photo-disclosure/v3';
    public const string CONTEXT_PHOTO_VERSION = 'ai-place-photo-disclosure/v4';
    public const string FISH_VISION_VERSION = 'ai-fish-recognition-disclosure/v1';
    public const string VISION_VERSION = 'ai-tackle-recognition-disclosure/v1';
    public const string VERSION = 'ai-disclosure/v2';
    public const string RANKING_VERSION = 'ai-ranking-disclosure/v2';


    /** @var array<string, mixed> */
    private const array DATA = [
        'session' => ['elapsed_seconds' => 'number', 'registered_bite_marks' => 'number', 'registered_catch_marks' => 'number', 'bait_change_marks' => 'number', 'point_change_marks' => 'number', 'method' => '=spinning,float,feeder,fly,carp,trolling,ice,sea', 'target_species' => 'species', 'recording_completeness' => '=unknown', 'applied_tactics_known' => 'bool'],
        'history' => ['selection_version' => '=personal-history/v1', 'selected_sessions_count' => 'number'],
        'tackle' => ['available_items_count' => 'number', 'items' => ['*' => ['category' => '=rods,reels,lines,lures,hooks,rigs,other', 'quantity' => 'number', 'length_m' => 'number', 'weight_kg' => 'number',
            'working_depth_m' => ['min' => 'number', 'max' => 'number']]]],
        'local_depth' => ['bands' => ['*' => ['from_m' => 'number', 'to_m' => 'number', 'min_m' => 'number', 'max_m' => 'number', 'cells' => 'number']]],
        'waterbody' => ['country_code' => 'country', 'kind' => '=lake,river,reservoir,pond,canal', 'area_m2' => 'number'],
        'depths' => ['mode' => '=A,B,C', 'mean_depth_m' => 'number', 'mean_depth_status' => '=reported,modelled,unknown', 'deepest_measured_class_m' => 'number', 'spatial_zones_included' => 'bool'],
        'profile' => ['experience' => '=beginner,amateur,experienced,professional', 'fishing_from' => '=shore,boat,both',
            'fishing_methods' => ['*' => '=spinning,float,feeder,fly,carp,trolling,ice,sea']],
        'weather' => ['hours' => ['*' => ['time' => 'instant', 'kind' => '=earlier_forecast,forecast', 'air_temperature_k' => 'number',
            'sea_level_pressure_pa' => 'number', 'wind_speed_m_s' => 'number', 'wind_gust_m_s' => 'number', 'wind_direction_deg' => 'number',
            'relative_humidity' => 'number', 'cloud_cover' => 'number', 'precipitation_next_hour_m' => 'number', 'thunder_probability' => 'number']],
            'pressure_change_pa' => ['3h' => 'number', '6h' => 'number', '12h' => 'number', '24h' => 'number', '48h' => 'number'], 'pressure_change_at' => 'instant'],
        'astronomy' => ['solar_events' => ['*' => ['type' => '=sunrise,sunset', 'time' => 'instant']], 'polar' => '=polar_day,polar_night',
            'moon_phase' => '=new_moon,full_moon,waxing_crescent,waxing_gibbous,waning_crescent,waning_gibbous',
            'moon_illuminated_fraction' => 'number', 'moon_phase_at' => 'instant', 'moonrise' => 'instant', 'moonset' => 'instant'],
        'weather_alerts' => ['alerts' => ['*' => ['event' => 'event', 'severity' => '=minor,moderate,severe,extreme,unknown',
            'certainty' => '=Observed,Likely,Possible,Unlikely,Unknown', 'urgency' => '=Immediate,Expected,Future,Past,Unknown',
            'level' => '=green,yellow,orange,red', 'onset' => 'instant', 'expires' => 'instant', 'sent' => 'instant']]],
        'species' => ['status' => '=observed,unknown', 'species' => ['*' => ['scientific_name' => 'species']],
            'basin_species' => ['*' => ['scientific_name' => 'species', 'presence_scope' => '=basin_context,river_context']],
            'truncated' => 'bool', 'checked_at' => 'instant', 'basin_excluded_count' => 'number'],
    ];

    /** @var list<string> */
    private const array SECTIONS = ['waterbody', 'depths', 'species', 'weather', 'astronomy', 'weather_alerts', 'profile', 'tackle', 'history',
        'regulations', 'accessibility', 'hydrology', 'population', 'fishing_pressure', 'route', 'session', 'local_depth'];

    public function matchesPhotoContextSection(string $name, stdClass $data): bool
    {
        return $this->matchesProjection($data, self::DATA[$name]);
    }

    public function matchesPhotoTackle(stdClass $data): bool
    {
        return $this->matchesProjection($data, self::DATA['tackle']['items']['*']);
    }

    private function matchesProjection(stdClass $data, mixed $shape): bool
    {
        try {
            return json_encode($data, JSON_THROW_ON_ERROR) === json_encode($this->select($data, $shape), JSON_THROW_ON_ERROR);
        } catch (AiDisclosureUnavailable) {
            return false;
        }
    }

    public function prepare(#[SensitiveParameter] stdClass $input): Disclosure
    {
        if (in_array(($input->schema_version ?? null), ['ai-tackle-recognition-input/v1','ai-fish-recognition-input/v1'], true)) {
            if (($input->task_type ?? null) !== ($input->schema_version === 'ai-fish-recognition-input/v1' ? 'FISH_RECOGNITION' : 'TACKLE_RECOGNITION') || ! in_array($input->language ?? null, ['en', 'de', 'ru', 'uk'], true) || ! is_array($input->photos) || count($input->photos) !== 1) {
                throw new AiDisclosureUnavailable();
            }
            $photo = $input->photos[0];
            if (! $photo instanceof stdClass || ! in_array($photo->media_type ?? null, ['image/jpeg', 'image/webp'], true)) {
                throw new AiDisclosureUnavailable();
            }
            $profile = ['schema_version' => $input->schema_version === 'ai-fish-recognition-input/v1' ? self::FISH_VISION_VERSION : self::VISION_VERSION, 'task_type' => $input->task_type, 'language' => $input->language, 'photos' => [['id' => 'photo_1', 'media_type' => $photo->media_type]]];
            if ($input->schema_version === 'ai-fish-recognition-input/v1') {
                $profile['reference'] = $input->reference;
                return new Disclosure(json_encode($profile, JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES), [], new stdClass());
            }
            return new Disclosure(json_encode($profile, JSON_THROW_ON_ERROR), [], new stdClass());
        }
        $photoVersion = match ($input->schema_version ?? null) {
            'ai-place-photo-analysis-input/v1' => self::PLACE_PHOTO_VERSION,
            'ai-place-photo-analysis-input/v2' => self::CASTING_PHOTO_VERSION,
            'ai-place-photo-analysis-input/v3' => self::COVERAGE_PHOTO_VERSION,
            'ai-place-photo-analysis-input/v4' => self::CONTEXT_PHOTO_VERSION,
            default => null,
        };
        $placePhoto = $photoVersion !== null;
        $photoContext = $photoVersion === self::CONTEXT_PHOTO_VERSION;
        $castingPhoto = $placePhoto && $photoVersion !== self::PLACE_PHOTO_VERSION;
        $sessionPhoto = $photoContext && isset($input->session_reference);
        if ($placePhoto && (($input->task_type ?? null) !== 'PHOTO_ANALYSIS' || ($input->grid ?? null) !== 'frame-grid-3x3/v1'
            || ! is_array($input->photos ?? null) || count($input->photos) > 1
            || ($input->photos === [] && ! $sessionPhoto)
            || ($input->photos !== [] && (! $input->photos[0] instanceof stdClass
                || ! in_array($input->photos[0]->media_type ?? null, ['image/jpeg', 'image/webp'], true))))) {
            throw new AiDisclosureUnavailable();
        }
        if ($placePhoto && ! $sessionPhoto && $input->tackle !== []) {
            throw new AiDisclosureUnavailable();
        }
        $noBite = ($input->schema_version ?? null) === ActiveFishingAdvice::INPUT;
        $history = ($input->schema_version ?? null) === \App\Shared\Contracts\FishingHistory\PersonalHistory::INPUT_VERSION;
        foreach (['relevant_history', 'constraints', 'photos'] as $field) {
            if ($input->{$field} !== [] && !($placePhoto && $field === 'photos') && !($history && $field === 'relevant_history')) {
                // These modules need reviewed task-specific extraction / sanitized media before transport.
                throw new AiDisclosureUnavailable();
            }
        }
        if (! is_string($input->language) || ! is_string($input->task_type)) {
            throw new AiDisclosureUnavailable();
        }
        $language = strtolower(explode('-', $input->language)[0]);
        if (! in_array($language, ['en', 'de', 'ru', 'uk'], true)) {
            throw new AiDisclosureUnavailable();
        }
        if (! $input->facts instanceof stdClass || ! $input->facts->sections instanceof stdClass) {
            throw new AiDisclosureUnavailable();
        }
        $ranking = ($input->schema_version ?? null) === 'ai-ranking-input/v1';
        $sections = new stdClass();
        $sources = [];
        $aliases = [];
        foreach (get_object_vars($input->facts->sections) as $name => $section) {
            $base = $ranking ? preg_replace('/^candidate_[1-9][0-9]*_/', '', $name) : $name;
            if (! in_array($base, self::SECTIONS, true) || ! $section instanceof stdClass) {
                throw new AiDisclosureUnavailable();
            }
            $allowedPhotoSections = ['waterbody', 'depths', ...($photoContext ? ['species'] : []),
                ...($sessionPhoto ? ['session', 'tackle', 'weather', 'astronomy', 'weather_alerts', 'local_depth'] : [])];
            if ($placePhoto && !in_array($name, $allowedPhotoSections, true)) {
                throw new AiDisclosureUnavailable();
            }
            $data = null;
            if ($section->data !== null) {
                if ($base === 'session' && !$noBite && !$sessionPhoto) {
                    throw new AiDisclosureUnavailable();
                }
                if ($base === 'history' && !$history) {
                    throw new AiDisclosureUnavailable();
                }
                $shape = self::DATA[$base] ?? null;
                if (($placePhoto || $noBite) && $base === 'waterbody') {
                    $shape = ['country_code' => 'country','kind' => '=lake,river,reservoir,regulated_lake,pond,canal,unknown','area_m2' => 'number'];
                }
                if ($photoContext && $base === 'waterbody') {
                    $shape += ['name' => 'catalogue_name', 'catalogue_latitude' => 'number', 'catalogue_longitude' => 'number'];
                }
                if ($photoContext && $base === 'species') {
                    $habitat = ['freshwater' => 'bool', 'lakes' => 'bool', 'streams' => 'bool'];
                    $shape['species']['*']['habitat'] = $habitat;
                    $shape['basin_species']['*']['habitat'] = $habitat;
                }
                if ($shape === null) {
                    throw new AiDisclosureUnavailable();
                }
                $data = $this->select($section->data, $shape);
                if (! $data instanceof stdClass || get_object_vars($data) === []) {
                    throw new AiDisclosureUnavailable();
                }
            }
            $refs = [];
            if (! is_array($section->sources)) {
                throw new AiDisclosureUnavailable();
            }
            foreach ($section->sources as $source) {
                if (! $source instanceof stdClass || ! is_string($source->id)) {
                    throw new AiDisclosureUnavailable();
                }
                $alias = $aliases[$source->id] ??= 'source_' . (count($aliases) + 1);
                $sources[$alias] = $source->id;
                $ref = ['id' => $alias];
                if (property_exists($source, 'expires_at')) {
                    $ref['expires_at'] = $this->select($source->expires_at, 'instant');
                }
                $refs[] = $ref;
            }
            $sections->{$name} = ['status' => $section->status, 'data' => $data, 'sources' => $refs,
                'reason' => $section->status === 'available' ? null : ($section->status === 'missing' ? 'data_unavailable' : 'partial_data'),
                'expires_at' => $this->select($section->expires_at, 'instant'), 'stale' => $section->stale];
        }
        $facts = ['collected_at' => $this->select($input->facts->collected_at, 'instant'), 'sections' => $sections, 'gaps' => $input->facts->gaps];
        // The daily collector's period is needed; identifiers and coordinates stay private.
        if (AiTaskType::tryFrom($input->task_type) === AiTaskType::DailyRecommendation || $ranking || ($noBite && isset($input->facts->period))) {
            $facts['period'] = $this->select($input->facts->period, ['start' => 'instant', 'end_exclusive' => 'instant']);
            if (($input->facts->location_role ?? null) === 'selected_fishing_point') {
                $facts['location_role'] = 'selected_fishing_point';
            }
        }
        $document = ['schema_version' => $noBite ? self::NO_BITE_VERSION : ($photoVersion ?? ($history ? self::HISTORY_VERSION : ($ranking ? self::RANKING_VERSION : self::VERSION))), 'task_type' => $input->task_type,
            'language' => $language, 'facts' => $facts];
        if ($ranking) {
            if (! is_array($input->candidates)) {
                throw new AiDisclosureUnavailable();
            }
            $document['candidates'] = [];
            foreach ($input->candidates as $candidate) {
                if (! $candidate instanceof stdClass || ! is_string($candidate->id ?? null)
                    || preg_match('/^candidate_[1-9][0-9]*$/D', $candidate->id) !== 1 || strlen($candidate->id) > 32) {
                    throw new AiDisclosureUnavailable();
                }
                $document['candidates'][] = ['id' => $candidate->id];
            }
        }
        if ($placePhoto) {
            $photo = $input->photos[0] ?? null;
            $document['photos'] = $photo instanceof stdClass ? [['id' => 'photo_1', 'media_type' => $photo->media_type]] : [];
            $document['grid'] = 'frame-grid-3x3/v1';
        }
        if ($photoContext && isset($input->frame_water_points)) {
            $document['frame_water_points'] = $this->select($input->frame_water_points, ['*' => ['*' => 'number']]);
        }
        if ($photoContext) {
            $document['activity'] = $this->select($input->activity, ['*' => ['species' => 'species', 'index' => 'number', 'regional' => 'bool', 'physiology' => array_fill_keys(ActiveFishingAdvice::PHYSIOLOGY_COMPONENTS, 'number')]]);
        }
        if ($castingPhoto) {
            $document['casting_method'] = $this->select($input->casting_method ?? null, '=float,fly,spinning,feeder,carp');
            $document['target_species'] = $this->select($input->target_species ?? null, 'species');
            $document['casting_candidates'] = $this->castingCandidates($input->casting_candidates ?? null, in_array($photoVersion, [self::COVERAGE_PHOTO_VERSION, self::CONTEXT_PHOTO_VERSION], true));
        }
        if ($history) {
            $document['relevant_history'] = $this->history($input->relevant_history);
        }
        $tackleAliases = [];
        if (! is_array($input->tackle) || count($input->tackle) > 1000) {
            throw new AiDisclosureUnavailable();
        }
        if ($input->tackle !== []) {
            $document['tackle'] = [];
            foreach ($input->tackle as $item) {
                if (! $item instanceof stdClass || ! is_string($item->id ?? null) || ! \Illuminate\Support\Str::isUuid($item->id) || ! $item->data instanceof stdClass || in_array($item->id, $tackleAliases, true)) {
                    throw new AiDisclosureUnavailable();
                }
                if (! is_string($item->data->category ?? null) || ! is_int($item->data->quantity ?? null) || $item->data->quantity < 1) {
                    throw new AiDisclosureUnavailable();
                }
                $alias = 'tackle_' . (count($tackleAliases) + 1);
                $tackleAliases[$alias] = $item->id;
                $document['tackle'][] = ['id' => $alias, 'data' => $this->select($item->data, ['category' => '=rods,reels,lines,lures,hooks,rigs,other', 'quantity' => 'number', 'length_m' => 'number', 'weight_kg' => 'number',
                    ...($sessionPhoto ? ['working_depth_m' => ['min' => 'number', 'max' => 'number']] : [])])];
            }
        }
        return new Disclosure(json_encode($document, JSON_THROW_ON_ERROR), $sources, $sections, $tackleAliases);
    }

    /** @return list<array<string,mixed>> */
    private function castingCandidates(mixed $candidates, bool $supportsCoverage): array
    {
        if (! is_array($candidates) || ! array_is_list($candidates) || count($candidates) > 16) {
            throw new AiDisclosureUnavailable();
        }
        $out = [];
        foreach ($candidates as $i => $candidate) {
            if (! $candidate instanceof stdClass || ($candidate->id ?? null) !== 'zone_' . ($i + 1)) {
                throw new AiDisclosureUnavailable();
            }
            $selected = $this->select($candidate, [
                'distance_min_m' => 'number', 'distance_max_m' => 'number',
                'depth_min_m' => 'number', 'depth_max_m' => 'number', 'quality' => 'number',
                'polygon' => ['*' => ['*' => 'number']],
                ...($supportsCoverage ? ['partial_depth_coverage' => 'bool'] : []),
            ]);
            if (! $selected instanceof stdClass) {
                throw new AiDisclosureUnavailable();
            }
            /** @var array<string, mixed> $fields */
            $fields = get_object_vars($selected);
            $out[] = ['id' => $candidate->id, ...$fields];
        }
        return $out;
    }

    /** @return list<array<string,mixed>> */
    private function history(mixed $records): array
    {
        if (!is_array($records) || !array_is_list($records) || count($records) > 8) {
            throw new AiDisclosureUnavailable();
        }
        $result = [];
        $ids = [];
        foreach ($records as $record) {
            if (!$record instanceof stdClass || !is_string($record->id ?? null)
                || !\Illuminate\Support\Str::isUuid($record->id) || in_array($record->id, $ids, true)
                || !($record->data ?? null) instanceof stdClass
                || ($record->data->projection_version ?? null) !== 'personal-history/v1'
                || !is_bool($record->data->negative_experience ?? null)
                || !is_bool($record->data->has_catch_photo ?? null)
                || $record->data->negative_experience === $record->data->has_catch_photo) {
                throw new AiDisclosureUnavailable();
            }
            $ids[] = $record->id;
            $data = $this->select($record->data, [
                'projection_version' => '=personal-history/v1', 'started_at' => 'instant', 'ended_at' => 'instant',
                'duration_seconds' => 'number', 'same_waterbody' => 'bool', 'local_month' => 'number', 'local_start_minute' => 'number',
                'condition_kind' => '=saved_forecast', 'conditions' => ['air_temperature_k' => 'number', 'sea_level_pressure_pa' => 'number', 'wind_speed_m_s' => 'number'],
                'target_species' => 'species', 'caught_species' => ['*' => 'species'], 'method' => '=spinning,float,feeder,fly,carp,trolling,ice,sea',
                'tackle_categories' => ['*' => '=rods,reels,lines,lures,hooks,rigs,other'],
                'catch_marks' => 'number', 'known_quantity_sum' => 'number', 'unknown_quantity_count' => 'number',
                'has_catch_photo' => 'bool', 'negative_experience' => 'bool',
                'outcome_basis' => '=catch_photo_presence_not_verified_catch_total',
            ]);
            $result[] = ['id' => 'history_' . count($ids), 'data' => $data];
        }
        if (strlen(json_encode($result, JSON_THROW_ON_ERROR)) > 32768) {
            throw new AiDisclosureUnavailable();
        }
        return $result;
    }

    private function select(mixed $value, mixed $shape): mixed
    {
        if ($value === null) {
            return null;
        }
        if (is_array($shape)) {
            if (array_key_exists('*', $shape)) {
                if (! is_array($value) || ! array_is_list($value) || count($value) > 1000) {
                    throw new AiDisclosureUnavailable();
                }
                return array_map(fn(mixed $item): mixed => $this->select($item, $shape['*']), $value);
            }
            if (! $value instanceof stdClass) {
                throw new AiDisclosureUnavailable();
            }
            $result = new stdClass();
            foreach ($shape as $field => $type) {
                $key = (string) $field;
                if (property_exists($value, $key)) {
                    $result->{$key} = $this->select($value->{$key}, $type);
                }
            }
            return $result;
        }
        $valid = match ($shape) {
            'number' => (is_int($value) || is_float($value)) && is_finite((float) $value),
            'bool' => is_bool($value),
            'catalogue_name' => is_string($value) && mb_strlen($value) <= 160 && preg_match('/^[^\p{C}]+$/uD', $value) === 1,
            'country' => is_string($value) && preg_match('/^[A-Z]{2}$/D', $value) === 1,
            'instant' => is_string($value) && DateTimeFormats::dateTime($value),
            'species' => is_string($value) && preg_match('/^[A-Z][a-z]{1,40} [a-z]{1,40}$/D', $value) === 1,
            'event' => is_string($value) && in_array($value, ['wind', 'rain', 'snow', 'ice', 'flood', 'thunderstorm', 'lightning', 'forestFire', 'avalanches',
                'coastalEvent', 'blowingSnow', 'drivingConditions', 'freezingRain', 'polarLow', 'stormSurge', 'unknown'], true),
            default => is_string($shape) && str_starts_with($shape, '=') && is_string($value) && in_array($value, explode(',', substr($shape, 1)), true),
        };
        if (! $valid) {
            throw new AiDisclosureUnavailable();
        }
        return $value;
    }
}
