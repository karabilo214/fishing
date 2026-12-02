<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Privacy\InputDisclosure;
use App\Shared\Contracts\Ai\AiDisclosureUnavailable;
use App\Shared\Contracts\Ai\AiResponseRejected;
use App\Shared\Contracts\Ai\AiTaskType;
use Tests\Support\AiContractFixture;

/**  */
function disclosureFixture(): stdClass
{
    $input = json_decode(AiContractFixture::json(AiContractFixture::input(AiTaskType::SessionSummary)), flags: JSON_THROW_ON_ERROR);
    $input->facts->sections->profile = (object) ['status' => 'available', 'data' => (object) ['experience' => 'beginner', 'fishing_from' => 'shore', 'fishing_methods' => ['spinning']],
        'sources' => [(object) ['id' => 'profile-private-source', 'updated_at' => '2026-12-01T11:00:00Z']], 'reason' => null, 'expires_at' => null, 'stale' => false];
    return $input;
}

it('selects approved scalar fields and drops arbitrary nested objects without forwarding them', function (): void {
    $input = disclosureFixture();
    $secret = 'PRIVATE_CANARY@example.invalid';
    foreach (['email', 'password', 'access_token', 'payment', 'full_history', 'coordinates', 'notes', 'unexpected'] as $field) {
        $input->facts->sections->profile->data->{$field} = (object) ['nested' => $secret];
    }
    $input->facts->sections->profile->sources[0]->url = 'https://example.invalid/?token=PRIVATE_CANARY';
    $input->facts->sections->profile->sources[0]->attribution = $secret;
    $input->facts->sections->profile->data->country_code = 'FI';
    $input->facts->waterbody_id = AiContractFixture::ID;
    $disclosure = (new InputDisclosure())->prepare($input);
    $wire = json_decode($disclosure->json, true, flags: JSON_THROW_ON_ERROR);
    expect($disclosure->json)->not->toContain('PRIVATE_CANARY', AiContractFixture::ID, 'profile-private-source', 'updated_at', 'country_code')
        ->and($wire['schema_version'])->toBe(InputDisclosure::VERSION)
        ->and($wire['facts']['sections']['profile']['data'])->toBe(['experience' => 'beginner', 'fishing_from' => 'shore', 'fishing_methods' => ['spinning']])
        ->and($wire['facts']['sections']['profile']['sources'])->toBe([['id' => 'source_1']]);
});

it('fails closed on unreviewed contexts instead of forwarding full history or raw media', function (string $field): void {
    $input = disclosureFixture();
    $input->{$field} = [(object) ['id' => 'private', 'data' => (object) ['secret' => 'PRIVATE_CANARY']]];
    expect(fn() => (new InputDisclosure())->prepare($input))->toThrow(AiDisclosureUnavailable::class);
})->with(['relevant_history', 'tackle', 'constraints', 'photos']);

it('rejects strings hidden under approved enum numeric or timestamp fields', function (string $field, mixed $value): void {
    $input = disclosureFixture();
    $input->facts->sections->profile->data->{$field} = $value;
    expect(fn() => (new InputDisclosure())->prepare($input))->toThrow(AiDisclosureUnavailable::class);
})->with([['experience', 'test@example.invalid'], ['fishing_methods', ['Bearer PRIVATE_CANARY']], ['fishing_from', (object) ['secret' => 'PRIVATE_CANARY']]]);

it('retains weather numbers and exact timestamps without point coordinates or nested provider metadata', function (): void {
    $input = disclosureFixture();
    $input->facts->sections->weather = clone $input->facts->sections->profile;
    $input->facts->sections->weather->data = (object) ['hours' => [(object) ['time' => '2026-12-01T12:00:00+00:00', 'air_temperature_k' => 278.15,
        'latitude' => 61.123456, 'sources' => ['secret'], 'symbol' => 'PRIVATE_CANARY']], 'pressure_change_pa' => (object) ['3h' => -120.5, '6h' => null], 'longitude' => 24.123456];
    $wire = json_decode((new InputDisclosure())->prepare($input)->json, true, flags: JSON_THROW_ON_ERROR);
    expect($wire['facts']['sections']['weather']['data'])->toBe(['hours' => [['time' => '2026-12-01T12:00:00+00:00', 'air_temperature_k' => 278.15]], 'pressure_change_pa' => ['3h' => -120.5, '6h' => null]]);
});

it('restores only declared source references without rewriting free interpretation', function (): void {
    $input = disclosureFixture();
    $disclosure = (new InputDisclosure())->prepare($input);
    $answer = AiContractFixture::output(AiTaskType::SessionSummary);
    $answer['recommendations'][0]['source_ids'] = ['source_1'];
    $answer['recommendations'][0]['reason'] = 'Free interpretation using source_1.';
    $answer['fact_claims'] = [['section' => 'profile', 'path' => '/experience', 'value' => 'beginner', 'source_ids' => ['source_1']]];
    $restored = json_decode($disclosure->restore(AiContractFixture::json($answer)), true, flags: JSON_THROW_ON_ERROR);
    expect($restored['recommendations'][0]['source_ids'])->toBe(['profile-private-source'])
        ->and($restored['fact_claims'][0]['source_ids'])->toBe(['profile-private-source'])
        ->and($restored['recommendations'][0]['reason'])->toBe('Free interpretation using source_1.');
    $answer['recommendations'][0]['source_ids'] = ['profile-private-source'];
    expect(fn() => $disclosure->restore(AiContractFixture::json($answer)))->toThrow(AiResponseRejected::class);
});

it('rejects oversized or deeply nested provider output before decoding aliases', function (Closure $makeAnswer): void {
    $disclosure = (new InputDisclosure())->prepare(disclosureFixture());
    expect(fn() => $disclosure->restore($makeAnswer()))->toThrow(AiResponseRejected::class);
})->with([static fn(): string => str_repeat('x', 2 * 1024 * 1024 + 1), static fn(): string => str_repeat('[', 65) . '0' . str_repeat(']', 65), static fn(): string => '{']);

it('rejects new fact sections with no disclosure profile', function (): void {
    $input = disclosureFixture();
    $input->facts->sections->account = $input->facts->sections->profile;
    expect(fn() => (new InputDisclosure())->prepare($input))->toThrow(AiDisclosureUnavailable::class);
});

it('rejects factual claims about fields that were never disclosed', function (): void {
    $input = disclosureFixture();
    $input->facts->sections->profile->data->email = 'PRIVATE_CANARY@example.invalid';
    $disclosure = (new InputDisclosure())->prepare($input);
    $answer = AiContractFixture::output(AiTaskType::SessionSummary);
    $answer['fact_claims'] = [['section' => 'profile', 'path' => '/email', 'value' => 'PRIVATE_CANARY@example.invalid', 'source_ids' => ['source_1']]];
    expect(fn() => $disclosure->restore(AiContractFixture::json($answer)))->toThrow(AiResponseRejected::class);
});

it('discloses bounded inventory aliases and restores only the supplied eligible references', function (): void {
    $input = disclosureFixture();
    $input->tackle = [(object) ['id' => AiContractFixture::ID, 'data' => (object) ['category' => 'rods', 'quantity' => 2, 'length_m' => 2.4, 'weight_kg' => null,
        'name' => 'PRIVATE_TACKLE_CANARY', 'notes' => 'PRIVATE_TACKLE_CANARY', 'type' => 'PRIVATE_TACKLE_CANARY', 'color' => 'PRIVATE_TACKLE_CANARY', 'manufacturer' => 'PRIVATE_TACKLE_CANARY', 'photos' => ['PRIVATE_TACKLE_CANARY']], 'source_ids' => []]];
    $projection = (new InputDisclosure())->prepare($input);
    expect($projection->json)->not->toContain(AiContractFixture::ID, 'PRIVATE_TACKLE_CANARY', 'manufacturer', 'photos');
    $wire = json_decode($projection->json, true, flags: JSON_THROW_ON_ERROR);
    expect($wire['tackle'][0])->toBe(['id' => 'tackle_1', 'data' => ['category' => 'rods', 'quantity' => 2, 'length_m' => 2.4, 'weight_kg' => null]]);
    $schema = file_get_contents(dirname(__DIR__, 3) . '/app/Modules/Ai/Resources/schemas/ai-output.v2.json');
    $projected = json_decode($projection->outputSchema($schema), true, flags: JSON_THROW_ON_ERROR);
    expect($projected['$defs']['recommendation']['properties']['tackle_ids']['items'])->toBe(['type' => 'string', 'enum' => ['tackle_1']]);
    $answer = AiContractFixture::output();
    $answer['recommendations'][0]['tackle_ids'] = ['tackle_1'];
    $restored = json_decode($projection->restore(AiContractFixture::json($answer)), true, flags: JSON_THROW_ON_ERROR);
    expect($restored['recommendations'][0]['tackle_ids'])->toBe([AiContractFixture::ID]);
    $answer['recommendations'][0]['tackle_ids'] = ['tackle_2'];
    expect(fn() => $projection->restore(AiContractFixture::json($answer)))->toThrow(AiResponseRejected::class);
});
