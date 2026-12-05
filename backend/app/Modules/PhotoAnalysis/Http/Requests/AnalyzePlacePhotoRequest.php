<?php

declare(strict_types=1);

namespace App\Modules\PhotoAnalysis\Http\Requests;

use App\Modules\PhotoAnalysis\Application\PhotoAnalysisRequests;
use App\Shared\Contracts\FishingHistory\ActiveFishingAdvice;
use App\Shared\Infrastructure\Http\AccountRequestScope;
use App\Shared\Security\ActorKey;
use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\ValidationException;

/** @phpstan-import-type CastingInput from PhotoAnalysisRequests */
final class AnalyzePlacePhotoRequest extends FormRequest
{
    public function authorize(): bool
    {
        $user = $this->user();
        return $user instanceof Authenticatable && AccountRequestScope::matches($this, ActorKey::identifier($user));
    }

    /** @return array<string,list<string>> */
    public function rules(): array
    {
        return [
            'media_id' => ['required_without:session_id', 'nullable', 'uuid'],
            'session_id' => ['sometimes', 'required', 'uuid'],
            'language' => ['required', 'in:en,de,ru,uk'],
            'target_species' => ['sometimes', 'string', 'regex:/^[A-Z][a-z]{1,40} [a-z]{1,40}$/D'],
            'waterbody_id' => ['sometimes', 'nullable', 'uuid'],
            'include_priorities' => ['sometimes', 'boolean:strict'],
            'activity' => ['sometimes', 'required', 'array', 'list', 'min:1', 'max:5'],
            'activity.*' => ['array:species,index,regional,physiology'],
            'activity.*.species' => ['required', 'distinct', 'string', 'regex:/^[A-Z][a-z]{1,40} [a-z]{1,40}$/D'],
            'activity.*.index' => ['required', 'numeric:strict', 'between:0,100'],
            'activity.*.regional' => ['required', 'boolean:strict'],
            'activity.*.physiology' => ['sometimes', 'array:' . implode(',', ActiveFishingAdvice::PHYSIOLOGY_COMPONENTS), 'min:1'],
            'activity.*.physiology.*' => ['numeric:strict', 'between:0,1'],
            'forecast_point' => ['sometimes', 'required', 'array:latitude,longitude'],
            'forecast_point.latitude' => ['required_with:forecast_point', 'numeric:strict', 'between:-90,90'],
            'forecast_point.longitude' => ['required_with:forecast_point', 'numeric:strict', 'between:-180,180'],
            'depth_bands' => ['sometimes', 'array', 'list', 'min:1', 'max:4'],
            'depth_bands.*' => ['array:from_m,to_m,min_m,max_m,cells'],
            'depth_bands.*.from_m' => ['required', 'integer:strict', 'in:0,20,40,100'],
            'depth_bands.*.to_m' => ['required', 'integer:strict', 'in:20,40,100,500'],
            'depth_bands.*.min_m' => ['required', 'numeric:strict', 'between:0,655.33'],
            'depth_bands.*.max_m' => ['present', 'nullable', 'numeric:strict', 'between:0,655.33'],
            'depth_bands.*.cells' => ['required', 'integer:strict', 'min:1'],
            'frame_water_points' => ['sometimes', 'array', 'list', 'max:27'],
            'frame_water_points.*' => ['required', 'array', 'list', 'size:2'],
            'frame_water_points.*.*' => ['required', 'numeric:strict', 'between:0.02,0.98'],
            'casting' => ['sometimes', 'required', 'array:method,target_species,candidates'],
            'casting.method' => ['required_with:casting', 'in:float,fly,spinning,feeder,carp'],
            'casting.target_species' => ['sometimes', 'nullable', 'string', 'regex:/^[A-Z][a-z]{1,40} [a-z]{1,40}$/D'],
            'casting.candidates' => ['required_with:casting', 'array', 'list', 'min:1', 'max:16'],
            'casting.candidates.*' => ['array:distance_min_m,distance_max_m,depth_min_m,depth_max_m,quality,partial_depth_coverage,polygon'],
            'casting.candidates.*.distance_min_m' => ['required', 'numeric:strict', 'between:0,200'],
            'casting.candidates.*.distance_max_m' => ['required', 'numeric:strict', 'between:0,200'],
            'casting.candidates.*.depth_min_m' => ['required', 'numeric:strict', 'between:0,655.33'],
            'casting.candidates.*.depth_max_m' => ['present', 'nullable', 'numeric:strict', 'between:0,655.33'],
            'casting.candidates.*.quality' => ['required', 'integer:strict', 'between:1,100'],
            'casting.candidates.*.partial_depth_coverage' => ['sometimes', 'required', 'boolean:strict'],
            'casting.candidates.*.polygon' => ['required', 'array', 'list', 'size:4'],
            'casting.candidates.*.polygon.*' => ['required', 'array', 'list', 'size:2'],
            'casting.candidates.*.polygon.*.*' => ['required', 'numeric:strict', 'between:0,1'],
        ];
    }

    protected function passedValidation(): void
    {
        if (array_diff(array_keys($this->all()), ['media_id', 'session_id', 'language', 'target_species', 'waterbody_id', 'casting', 'activity', 'include_priorities', 'depth_bands', 'forecast_point', 'frame_water_points']) !== []) {
            throw ValidationException::withMessages(['request' => ['Unsupported photo analysis fields.']]);
        }
        if ($this->validated('target_species') !== null && $this->validated('session_id') === null) {
            throw ValidationException::withMessages(['target_species' => ['A selected target requires an active fishing session.']]);
        }
        if ($this->validated('activity') !== null && $this->validated('waterbody_id') === null) {
            throw ValidationException::withMessages(['activity' => ['An activity assessment requires a waterbody.']]);
        }
        /** @var array{latitude:int|float,longitude:int|float}|null $point */
        $point = $this->validated('forecast_point');
        if ($point !== null && ($this->validated('session_id') === null || $this->validated('waterbody_id') === null
            || abs($point['latitude'] - round($point['latitude'], 2)) > 1e-9
            || abs($point['longitude'] - round($point['longitude'], 2)) > 1e-9)) {
            throw ValidationException::withMessages(['forecast_point' => ['A coarse forecast point requires a fishing session and waterbody.']]);
        }
        /** @var list<array{from_m:int,to_m:int,min_m:float|int,max_m:float|int|null}> $bands */
        $bands = $this->validated('depth_bands') ?? [];
        if ($bands !== [] && ($this->validated('session_id') === null || $this->validated('waterbody_id') === null)) {
            throw ValidationException::withMessages(['depth_bands' => ['Local depth bands require a fishing session and waterbody.']]);
        }
        $previous = -1;
        $limits = [0 => 20, 20 => 40, 40 => 100, 100 => 500];
        foreach ($bands as $band) {
            if ($band['from_m'] <= $previous || $limits[$band['from_m']] !== $band['to_m']
                || ($band['max_m'] !== null && $band['min_m'] > $band['max_m'])) {
                throw ValidationException::withMessages(['depth_bands' => ['Invalid local depth range.']]);
            }
            $previous = $band['from_m'];
        }
        if ($this->validated('frame_water_points') !== null
            && ($this->validated('media_id') === null || $this->validated('casting') !== null)) {
            throw ValidationException::withMessages(['frame_water_points' => ['Frame water points require a photo without projected casting zones.']]);
        }
        /** @var CastingInput|null $casting */
        $casting = $this->validated('casting');
        if ($casting === null) {
            return;
        }
        if ($this->validated('waterbody_id') === null) {
            throw ValidationException::withMessages(['casting' => ['Casting candidates require a waterbody and method.']]);
        }
        foreach ($casting['candidates'] as $candidate) {
            if ($candidate['distance_min_m'] >= $candidate['distance_max_m']
                || ($candidate['depth_max_m'] !== null && $candidate['depth_min_m'] > $candidate['depth_max_m'])) {
                throw ValidationException::withMessages(['casting' => ['Invalid candidate range.']]);
            }
        }
    }
}
