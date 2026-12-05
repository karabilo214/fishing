<?php

declare(strict_types=1);

namespace App\Modules\PhotoAnalysis\Http\Requests;

use App\Modules\PhotoAnalysis\Application\PhotoAnalysisRequests;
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
            'media_id' => ['required', 'uuid'],
            'language' => ['required', 'in:en,de,ru,uk'],
            'waterbody_id' => ['sometimes', 'nullable', 'uuid'],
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
        if (array_diff(array_keys($this->all()), ['media_id', 'language', 'waterbody_id', 'casting']) !== []) {
            throw ValidationException::withMessages(['request' => ['Unsupported photo analysis fields.']]);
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
