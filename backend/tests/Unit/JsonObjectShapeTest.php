<?php

declare(strict_types=1);

use App\Shared\DTO\JsonObjectShape;

it('retains empty and numeric-key objects separately from arrays in nested history', function (): void {
    $json = '{"snapshot":{"map":{},"list":[],"numeric":{"0":"first"},"rows":[{"object":{},"list":[]}]}}';
    $decoded = json_decode($json, true, flags: JSON_THROW_ON_ERROR);
    expect(json_encode(JsonObjectShape::preserve($decoded, $json), JSON_THROW_ON_ERROR))->toBe($json);
});

it('uses raw JSON only for shape and keeps validated values and keys authoritative', function (): void {
    $raw = '{"snapshot":{"empty":{},"discarded_secret":"not copied","value":"raw"},"discarded":"not copied"}';
    $validated = ['snapshot' => ['empty' => [], 'value' => 'validated', 'added' => ['new']]];
    expect(json_encode(JsonObjectShape::preserve($validated, $raw), JSON_THROW_ON_ERROR))
        ->toBe('{"snapshot":{"empty":{},"value":"validated","added":["new"]}}');
});

it('keeps existing callers unchanged without a raw document', function (): void {
    $value = ['data' => []];
    expect(JsonObjectShape::preserve($value, null))->toBe($value);
});
