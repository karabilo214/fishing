<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Http\Requests;

use Illuminate\Foundation\Http\FormRequest;

final class TripPlaceSearchRequest extends FormRequest
{
    /** @return array<string,list<string>> */
    public function rules(): array
    {
        return ['text' => ['required', 'string'], 'language' => ['sometimes', 'nullable', 'string', 'regex:/^[a-z]{2}$/D']];
    }

    public function text(): string
    {
        $text = $this->validated('text');
        return is_string($text) ? $text : '';
    }

    public function language(): ?string
    {
        $language = $this->validated('language');
        return is_string($language) ? $language : null;
    }
}
