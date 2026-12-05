<?php

declare(strict_types=1);

namespace App\Modules\Tackle\Application;

use App\Modules\Tackle\Domain\Catalogue;
use Closure;
use Illuminate\Contracts\Validation\Factory;
use Illuminate\Validation\ValidationException;

final readonly class TackleRules
{
    public const array OPTIONAL = ['type', 'color', 'size', 'material', 'manufacturer', 'model', 'notes', 'length_m', 'weight_kg', 'working_depth_m'];
    public function __construct(private Factory $validator) {}

    /** @return array<string,list<string|Closure>> */
    public static function rules(bool $partial = false): array
    {
        $rules = ['category' => [$partial ? 'sometimes' : 'required', 'string', 'in:' . implode(',', array_keys(Catalogue::categories()))],
            'name' => [$partial ? 'sometimes' : 'required', 'string', 'max:255'], 'quantity' => ['sometimes', 'integer', 'min:0', 'max:2147483647'],
            'available' => ['sometimes', 'boolean'], 'archived' => ['sometimes', 'boolean'], 'photo_ids' => ['sometimes', 'array', 'list'], 'photo_ids.*' => ['required', 'uuid', 'distinct:ignore_case']];
        foreach (self::OPTIONAL as $key) {
            $rules[$key] = match ($key) {
                'length_m', 'weight_kg' => ['sometimes', 'nullable', self::measurement(...)],
                'working_depth_m' => ['sometimes', 'nullable', 'array:min,max', 'required_array_keys:min,max'],
                default => ['sometimes', 'nullable', 'string', $key === 'notes' ? 'max:10000' : 'max:255'],
            };
        }
        $rules['working_depth_m.min'] = ['sometimes', 'numeric', 'lte:working_depth_m.max', self::measurement(...)];
        $rules['working_depth_m.max'] = ['sometimes', 'numeric', self::measurement(...)];
        return $rules;
    }

    private static function measurement(string $attribute, mixed $value, Closure $fail): void
    {
        if ((! is_int($value) && ! is_float($value)) || ! is_finite((float) $value) || $value < 0) {
            $fail('A finite nonnegative number in base units is required.');
        }
    }

    /**
 * @param array<string,mixed> $input
 * @return array<string,mixed> */
    public function validate(array $input, bool $partial = false): array
    {
        $allowed = array_filter(array_keys(self::rules($partial)), static fn(string $key): bool => ! str_contains($key, '.'));
        if (array_diff(array_keys($input), $allowed) !== []) {
            throw ValidationException::withMessages(['request' => ['Unsupported tackle fields.']]);
        }
        /** @var array<string,mixed> $valid */
        $valid = $this->validator->make($input, self::rules($partial))->validate();
        foreach (['available', 'archived'] as $key) {
            if (isset($valid[$key])) {
                $valid[$key] = (bool) $valid[$key];
            }
        }
        if (isset($valid['quantity']) && (is_int($valid['quantity']) || is_string($valid['quantity']))) {
            $valid['quantity'] = (int) $valid['quantity'];
        }
        foreach (['length_m', 'weight_kg'] as $key) {
            if (isset($valid[$key]) && (is_int($valid[$key]) || is_float($valid[$key]))) {
                $valid[$key] = (float) $valid[$key];
            }
        }
        if (isset($valid['working_depth_m'])) {
            /** @var array{min:int|float,max:int|float} $range */
            $range = $valid['working_depth_m'];
            $valid['working_depth_m'] = ['min' => (float) $range['min'], 'max' => (float) $range['max']];
        }
        if (isset($valid['photo_ids'])) {
            /** @var list<string> $photos */
            $photos = $valid['photo_ids'];
            $valid['photo_ids'] = array_map(strtolower(...), $photos);
        }
        return $partial ? $valid : array_replace(array_fill_keys(self::OPTIONAL, null), ['quantity' => 1, 'available' => true, 'archived' => false, 'photo_ids' => []], $valid);
    }
}
