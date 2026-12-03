<?php

declare(strict_types=1);

namespace App\Modules\Admin\Http\Requests;

use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\ValidationException;

final class CatalogueRequest extends FormRequest
{
    public function authorize(): bool
    {
        return true;
    }
    /** @return array<string,mixed> */
    public function rules(): array
    {
        if ($this->isMethod('GET')) {
            return ['source_version' => ['sometimes','regex:/^[a-f0-9]{64}$/D'],'q' => ['sometimes','string','max:255'],'after' => $this->is('admin-api/v1/catalogues/measurement-models/*/versions') ? ['sometimes','regex:/^[a-f0-9]{64}$/D'] : ['sometimes','uuid','lowercase'],'limit' => ['sometimes','integer','min:1','max:50'],'kind' => ['sometimes','in:species,measurement_model,tackle_categories']];
        }
        $publish = $this->routeIs('admin.catalogues.publish');
        $update = $this->isMethod('PATCH');
        return ['payload' => [$publish ? 'prohibited' : 'required','array'],'reason' => ['required','string','min:3','max:500'],'base_version' => [$update || $publish ? 'required' : 'prohibited','integer','min:1'],'base_active_version' => [$update ? 'prohibited' : ($publish || $this->routeIs('admin.catalogues.species.create') || $this->is('admin-api/v1/catalogues/tackle-categories/drafts') ? 'present' : 'sometimes'),'nullable','regex:/^[a-f0-9]{64}$/D'],'source_version' => [$this->routeIs('admin.catalogues.species.create') ? 'required' : 'prohibited','regex:/^[a-f0-9]{64}$/D'],'reviewed' => $publish ? ['required','accepted'] : ['prohibited']];
    }
    protected function passedValidation(): void
    {
        $allowed = array_keys($this->rules());
        foreach (array_keys($this->all()) as $key) {
            if (!in_array($key, $allowed, true)) {
                throw ValidationException::withMessages([$key => 'Unsupported field.']);
            }
        }
    }
    /** @return array<string,mixed> */
    public function filters(): array
    {
        $data = $this->validated();
        if (isset($data['limit'])) {
            $data['limit'] = $this->integer('limit');
        }return $data;
    }
    /** @return array<string,mixed> */
    public function payload(): array
    {/** @var array<string,mixed> $payload */$payload = $this->validated('payload');
        return $payload;
    }
    public function baseVersion(): int
    {
        return $this->integer('base_version');
    }
    public function text(string $key): string
    {
        $value = $this->validated($key);
        return is_string($value) ? $value : '';
    }
    public function nullableText(string $key): ?string
    {
        $value = $this->validated($key);
        return is_string($value) ? $value : null;
    }
}
