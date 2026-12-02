<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Http\Requests;

use Closure;
use Illuminate\Foundation\Http\FormRequest;

final class TripDraftRequest extends FormRequest
{
    /** @return array<string,list<string|Closure>> */
    public function rules(): array
    {
        return \App\Modules\TripPlanning\Application\TripDraftRules::rules();
    }

    /** @return array<string,mixed> */
    public function draft(): array
    {
        return \App\Modules\TripPlanning\Application\TripDraftRules::normalise($this->validated());
    }
}
