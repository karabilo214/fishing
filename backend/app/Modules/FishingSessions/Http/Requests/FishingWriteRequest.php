<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Http\Requests;

use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\ValidationException;
use stdClass;

final class FishingWriteRequest extends FormRequest
{
    /** @return array<string,list<string>> */
    public function rules(): array
    {
        return ['id' => ['sometimes', 'uuid'], 'base_version' => ['nullable', 'integer', 'min:1'], 'data' => ['required', 'array']];
    }

    /** Raw history values bypass generic whitespace/null normalisation middleware.
     * @return array<string,mixed>
     */
    public function rawData(): array
    {
        /** @var array<string,mixed> $data */
        $data = json_decode($this->dataJson(), true, 512, JSON_THROW_ON_ERROR);
        return $data;
    }

    public function dataJson(): string
    {
        $body = json_decode($this->getContent(), false, 512, JSON_THROW_ON_ERROR);
        if (! $body instanceof stdClass || ! ($body->data ?? null) instanceof stdClass) {
            throw ValidationException::withMessages(['data' => ['A JSON object envelope is required.']]);
        }
        return json_encode($body->data, JSON_THROW_ON_ERROR);
    }

    protected function passedValidation(): void
    {
        if (array_diff(array_keys($this->all()), ['id', 'base_version', 'data']) !== []) {
            throw ValidationException::withMessages(['request' => ['Unsupported history fields.']]);
        }
    }
}
