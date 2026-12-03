<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Generation\ModelAdapters;
use App\Modules\Ai\Application\Privacy\InputDisclosure;
use App\Modules\Ai\Infrastructure\Http\AnthropicMessagesAdapter;
use App\Modules\Ai\Infrastructure\Http\OpenAiResponsesAdapter;
use App\Modules\Media\Application\AiPhotoProjector;
use App\Shared\Contracts\Ai\AiCallFailure;
use App\Shared\Contracts\Ai\AiConfigurationUnavailable;
use App\Shared\Contracts\Ai\AiContractDirection;
use App\Shared\Contracts\Ai\AiContractViolation;
use App\Shared\Contracts\Ai\AiDisclosureUnavailable;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiModelCall;
use App\Shared\Contracts\Ai\AiModelImage;
use App\Shared\Contracts\Ai\AiTaskConfiguration;
use App\Shared\Contracts\Ai\AiTaskType;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

pest()->extend(TestCase::class);

function placePhotoConfiguration(string $provider = 'openai'): AiTaskConfiguration
{
    return new AiTaskConfiguration(AiTaskType::PhotoAnalysis, 'photo-fixture/v1', 'synthetic-model', $provider, 'synthetic-snapshot', true, 4096, 'fixture/v1', 'Synthetic instruction.', hash('sha256', 'Synthetic instruction.'), 'ai-place-photo-analysis-input/v1', 'ai-place-photo-analysis-output/v1', 512);
}

/** @return array<string,mixed> */
function placePhotoInput(): array
{
    return [
        'schema_version' => 'ai-place-photo-analysis-input/v1', 'task_type' => 'PHOTO_ANALYSIS',
        'language' => 'uk', 'grid' => 'frame-grid-3x3/v1', 'relevant_history' => [], 'tackle' => [], 'constraints' => [],
        'photos' => [['id' => 'c03d5581-d239-493f-bf51-558080360503', 'media_type' => 'image/jpeg', 'sha256' => str_repeat('a', 64)]],
        'facts' => ['schema' => 'ai-facts/v1', 'collected_at' => '2026-12-03T12:00:00Z',
            'waterbody_id' => '69b9b93d-a75c-4c21-afd0-4a6f3a0b56c0',
            'sections' => ['waterbody' => ['status' => 'available', 'data' => ['country_code' => 'UA', 'kind' => 'river', 'area_m2' => null, 'name' => 'PRIVATE_NAME', 'centroid' => ['latitude' => 46.1, 'longitude' => 32.2]],
                'sources' => [['id' => 'PRIVATE_SOURCE', 'url' => 'https://example.invalid/?token=PRIVATE_TOKEN']],
                'reason' => null, 'expires_at' => null, 'stale' => false]], 'gaps' => []],
    ];
}

it('minimizes place photos and public context without sending identity location names or raw sources', function (): void {
    $input = placePhotoInput();
    $disclosure = app(InputDisclosure::class)->prepare(json_decode(json_encode($input, JSON_THROW_ON_ERROR)));
    expect($disclosure->json)->not->toContain('PRIVATE_', $input['photos'][0]['id'], $input['photos'][0]['sha256'], $input['facts']['waterbody_id'], 'latitude', 'longitude', 'centroid');
    $wire = json_decode($disclosure->json, true, flags: JSON_THROW_ON_ERROR);
    expect($wire['schema_version'])->toBe(InputDisclosure::PLACE_PHOTO_VERSION)
        ->and($wire['photos'])->toBe([['id' => 'photo_1', 'media_type' => 'image/jpeg']])
        ->and($wire['facts']['sections']['waterbody']['data'])->toBe(['country_code' => 'UA', 'kind' => 'river', 'area_m2' => null]);
    $restored = json_decode($disclosure->restore(json_encode(['recommendations' => [['source_ids' => ['source_1']]]], JSON_THROW_ON_ERROR)), true);
    expect($restored['recommendations'][0]['source_ids'])->toBe(['PRIVATE_SOURCE']);
});

it('rejects unreviewed place context before transport', function (string $field): void {
    $input = placePhotoInput();
    if ($field === 'tackle') {
        $input['tackle'] = [['id' => 'f1562a6b-7606-4a85-a244-fc96db606732', 'data' => ['category' => 'rods', 'quantity' => 1], 'source_ids' => []]];
    } else {
        $input['facts']['sections'][$field] = $input['facts']['sections']['waterbody'];
    }
    expect(fn() => app(InputDisclosure::class)->prepare(json_decode(json_encode($input, JSON_THROW_ON_ERROR))))->toThrow(AiDisclosureUnavailable::class);
})->with(['tackle', 'profile', 'weather', 'regulations']);

it('keeps frame-cell findings typed and refuses geographic fields and wrong task schemas', function (): void {
    $contracts = app(AiJsonContracts::class);
    $output = ['schema_version' => 'ai-place-photo-analysis-output/v1', 'task_type' => 'PHOTO_ANALYSIS', 'status' => 'partial',
        'data_quality' => 'partial', 'recommendations' => [], 'missing_data' => ['depths'], 'valid_until' => null, 'fact_claims' => [],
        'findings' => [['kind' => 'observation', 'cells' => ['A1', 'B2'], 'text' => 'Visible reeds.', 'confidence' => null]]];
    expect($contracts->output(placePhotoConfiguration(), json_encode($output, JSON_THROW_ON_ERROR))->findings[0]->cells)->toBe(['A1', 'B2']);
    foreach (['latitude', 'longitude', 'depth_m', 'distance_m'] as $key) {
        $forged = $output;
        $forged['findings'][0][$key] = 1.0;
        expect(fn() => $contracts->output(placePhotoConfiguration(), json_encode($forged, JSON_THROW_ON_ERROR)))->toThrow(AiContractViolation::class);
    }
    $output['findings'][0]['cells'] = ['A4'];
    expect(fn() => $contracts->output(placePhotoConfiguration(), json_encode($output, JSON_THROW_ON_ERROR)))->toThrow(AiContractViolation::class);
    expect(fn() => $contracts->schema(AiTaskType::FishRecognition, AiContractDirection::Output, 'ai-place-photo-analysis-output/v1'))->toThrow(AiConfigurationUnavailable::class);
});

it('sends a sanitized full-frame image and contextual facts through either memory-only adapter', function (string $provider): void {
    config(['ai.providers.' . $provider => ['enabled' => true, 'api_key' => 'SYNTHETIC_PHOTO_KEY']]);
    Http::preventStrayRequests();
    $captured = null;
    Http::fake(['api.' . $provider . '.com/*' => function ($request) use (&$captured, $provider) {
        expect($request->toPsrRequest()->getBody()->getMetadata('uri'))->toBe('php://memory');
        $captured = $request->data();
        return Http::response($provider === 'openai'
            ? ['object' => 'response', 'status' => 'completed', 'output' => [['type' => 'message', 'role' => 'assistant', 'content' => [['type' => 'output_text', 'text' => '{}']]]]]
            : ['type' => 'message', 'role' => 'assistant', 'stop_reason' => 'end_turn', 'content' => [['type' => 'text', 'text' => '{}']]]);
    }]);
    $image = imagecreatetruecolor(4, 2);
    ob_start();
    imagejpeg($image);
    $bytes = (string) ob_get_clean();
    unset($image);
    $projection = (new AiPhotoProjector())->render($bytes, 'image/jpeg', hash('sha256', $bytes), 4, 2);
    $input = app(InputDisclosure::class)->prepare(json_decode(json_encode(placePhotoInput(), JSON_THROW_ON_ERROR)));
    $adapter = app($provider === 'openai' ? OpenAiResponsesAdapter::class : AnthropicMessagesAdapter::class);
    expect($adapter->revisionFor(placePhotoConfiguration($provider)))->not->toBe($adapter->revision());
    expect((new ModelAdapters([$adapter]))->configurationRevision(placePhotoConfiguration($provider)))->toBe($adapter->revisionFor(placePhotoConfiguration($provider)));
    $schema = app(AiJsonContracts::class)->schema(AiTaskType::PhotoAnalysis, AiContractDirection::Output, 'ai-place-photo-analysis-output/v1');
    $adapter->generate(new AiModelCall(placePhotoConfiguration($provider), $input->json, $schema, 2, str_repeat('a', 64), [new AiModelImage('photo_1', $projection)]));
    $parts = $provider === 'openai' ? $captured['input'][1]['content'] : $captured['messages'][0]['content'];
    expect(json_decode($parts[0]['text'], true))->toBe(json_decode($input->json, true));
    Http::assertSentCount(1);
})->with(['openai', 'anthropic']);

it('refuses forged private photo facts at the adapter boundary', function (string $case): void {
    config(['ai.providers.openai' => ['enabled' => true, 'api_key' => 'SYNTHETIC_PHOTO_KEY']]);
    Http::preventStrayRequests();
    $wire = json_decode(app(InputDisclosure::class)->prepare(json_decode(json_encode(placePhotoInput(), JSON_THROW_ON_ERROR)))->json, true);
    match ($case) {
        'coordinates' => $wire['facts']['sections']['waterbody']['data']['latitude'] = 46.1,
        'source' => $wire['facts']['sections']['waterbody']['sources'][0]['id'] = 'PRIVATE_SOURCE',
        'source_expiry' => $wire['facts']['sections']['waterbody']['sources'][0]['expires_at'] = 'PRIVATE_TEXT',
        'task' => $wire['task_type'] = 'FISH_RECOGNITION',
        'grid' => $wire['grid'] = 'geographic-10m',
    };
    $image = imagecreatetruecolor(2, 2);
    ob_start();
    imagejpeg($image);
    $bytes = (string) ob_get_clean();
    unset($image);
    $projection = (new AiPhotoProjector())->render($bytes, 'image/jpeg', hash('sha256', $bytes), 2, 2);
    expect(fn() => app(OpenAiResponsesAdapter::class)->generate(new AiModelCall(placePhotoConfiguration(), json_encode($wire, JSON_THROW_ON_ERROR), '{}', 2, str_repeat('a', 64), [new AiModelImage('photo_1', $projection)])))->toThrow(AiCallFailure::class);
    Http::assertNothingSent();
})->with(['coordinates', 'source', 'source_expiry', 'task', 'grid']);
