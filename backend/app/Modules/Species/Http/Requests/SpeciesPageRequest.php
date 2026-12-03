<?php

declare(strict_types=1);

namespace App\Modules\Species\Http\Requests;

use Illuminate\Foundation\Http\FormRequest;

final class SpeciesPageRequest extends FormRequest
{
    public function authorize(): bool
    {
        return true;
    }
    /**
     * @return array<string,list<string>> */
    public function rules(): array
    {
        return ['schema_version' => ['sometimes','in:v1,v2'],'version' => ['required','regex:/^[a-f0-9]{64}$/D'],'after' => ['sometimes','uuid','lowercase']];
    }
}
