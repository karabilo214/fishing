<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Http\Requests;

use Illuminate\Foundation\Http\FormRequest;
use stdClass;

final class ResolveActiveRequest extends FormRequest
{
    /** Device history must keep its original whitespace and empty strings.
     * @return array<string,mixed>
     */
    public function rawInput(): array
    {
        $raw = json_decode($this->getContent(), false, 512, JSON_THROW_ON_ERROR);
        if (! $raw instanceof stdClass) {
            throw \Illuminate\Validation\ValidationException::withMessages(['request' => ['A JSON object is required.']]);
        }
        /** @var array<string,mixed> $input */
        $input = json_decode($this->getContent(), true, 512, JSON_THROW_ON_ERROR);
        return $input;
    }

    /** @return array<string,list<string>> */
    public function rules(): array
    {
        return ['selected_id' => ['required', 'uuid'], 'sessions' => ['required', 'array', 'list', 'size:2'], 'sessions.*.id' => ['required', 'uuid', 'distinct:ignore_case'], 'sessions.*.base_version' => ['nullable', 'integer', 'min:1'], 'sessions.*.data' => ['required', 'array'], 'ended_at' => ['required', 'string']];
    }
}
