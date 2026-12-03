<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Privacy\InputDisclosure;
use App\Modules\Ai\Infrastructure\Http\AnthropicMessagesAdapter;
use App\Modules\Ai\Infrastructure\Http\OpenAiResponsesAdapter;
use App\Modules\Media\Application\AiPhotoProjector;
use App\Shared\Contracts\Ai\AiCallFailure;
use App\Shared\Contracts\Ai\AiContractDirection;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiModelCall;
use App\Shared\Contracts\Ai\AiModelImage;
use App\Shared\Contracts\Ai\AiTaskConfiguration;
use App\Shared\Contracts\Ai\AiTaskType;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

pest()->extend(TestCase::class);

it('keeps reference text in UTF-8 rather than expanding it into Unicode escapes', function (): void {
    $description = 'Линейка 📏';
    $input = (object) [
        'schema_version' => 'ai-fish-recognition-input/v1',
        'task_type' => 'FISH_RECOGNITION',
        'language' => 'ru',
        'photos' => [(object) ['media_type' => 'image/jpeg']],
        'reference' => (object) ['description' => $description, 'length_m' => 0.3],
    ];
    $disclosure = (new InputDisclosure())->prepare($input);
    expect($disclosure->json)->toContain($description)->not->toContain('\\u');
    expect(json_decode($disclosure->json, flags: JSON_THROW_ON_ERROR)->reference->description)->toBe($description);
});

it('sends a compact task-specific fish schema and minimized reference through either vision adapter', function (string $provider): void {
    config(['ai.providers.' . $provider => ['enabled' => true,'api_key' => 'SYNTHETIC_FISH_KEY']]);
    Http::preventStrayRequests();
    $captured = null;
    Http::fake(['api.' . $provider . '.com/*' => function ($request) use (&$captured, $provider) {
        expect($request->toPsrRequest()->getBody()->getMetadata('uri'))->toBe('php://memory');
        $captured = $request->data();
        return Http::response($provider === 'openai' ? ['object' => 'response','status' => 'completed','output' => [['type' => 'message','role' => 'assistant','content' => [['type' => 'output_text','text' => '{}']]]]] : ['type' => 'message','role' => 'assistant','stop_reason' => 'end_turn','content' => [['type' => 'text','text' => '{}']]]);
    }]);
    $image = imagecreatetruecolor(4, 2);
    ob_start();
    imagejpeg($image);
    $bytes = (string) ob_get_clean();
    unset($image);
    $projection = (new AiPhotoProjector())->render($bytes, 'image/jpeg', hash('sha256', $bytes), 4, 2);
    $profile = ['schema_version' => InputDisclosure::FISH_VISION_VERSION,'task_type' => 'FISH_RECOGNITION','language' => 'en','photos' => [['id' => 'photo_1','media_type' => 'image/jpeg']],'reference' => ['description' => 'Synthetic ruler','length_m' => 1.0]];
    $config = new AiTaskConfiguration(AiTaskType::FishRecognition, 'fish-fixture/v1', 'synthetic-model', $provider, 'synthetic-snapshot', true, 4096, 'fixture/v1', 'Synthetic instruction.', hash('sha256', 'Synthetic instruction.'), 'ai-fish-recognition-input/v1', 'ai-fish-recognition-output/v1', 512);
    $schema = app(AiJsonContracts::class)->schema(AiTaskType::FishRecognition, AiContractDirection::Output, 'ai-fish-recognition-output/v1');
    expect($schema)->not->toContain("\n", '"fact_claim":')->and(strlen($schema))->toBeLessThan(4000);
    app($provider === 'openai' ? OpenAiResponsesAdapter::class : AnthropicMessagesAdapter::class)->generate(new AiModelCall($config, json_encode($profile, JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION), $schema, 2, str_repeat('a', 64), [new AiModelImage('photo_1', $projection)]));
    $parts = $provider === 'openai' ? $captured['input'][1]['content'] : $captured['messages'][0]['content'];
    expect(json_decode($parts[0]['text'], true))->toBe($profile);
    expect($provider === 'openai' ? $captured['input'][0]['content'] : $captured['system'])->toContain($schema);
    Http::assertSentCount(1);
})->with(['openai','anthropic']);

it('rejects mismatched fish task contracts and extra reference fields before any HTTP dispatch', function (string $case): void {
    config(['ai.providers.openai' => ['enabled' => true,'api_key' => 'SYNTHETIC_FISH_KEY']]);
    Http::preventStrayRequests();
    $image = imagecreatetruecolor(2, 2);
    ob_start();
    imagejpeg($image);
    $bytes = (string) ob_get_clean();
    unset($image);
    $projection = (new AiPhotoProjector())->render($bytes, 'image/jpeg', hash('sha256', $bytes), 2, 2);
    $profile = ['schema_version' => InputDisclosure::FISH_VISION_VERSION,'task_type' => $case === 'task' ? 'TACKLE_RECOGNITION' : 'FISH_RECOGNITION','language' => 'en','photos' => [['id' => 'photo_1','media_type' => 'image/jpeg']],'reference' => null];
    if ($case === 'reference') {
        $profile['reference'] = ['description' => 'ruler','length_m' => 1,'owner_id' => 'PRIVATE_CANARY'];
    }
    if ($case === 'extra') {
        $profile['catalogue_version'] = str_repeat('a', 64);
    }
    $config = new AiTaskConfiguration($case === 'task' ? AiTaskType::TackleRecognition : AiTaskType::FishRecognition, 'fish-fixture/v1', 'synthetic-model', 'openai', 'synthetic-snapshot', true, 4096, 'fixture/v1', 'Synthetic instruction.', hash('sha256', 'Synthetic instruction.'), 'ai-fish-recognition-input/v1', $case === 'contract' ? 'ai-tackle-recognition-output/v1' : 'ai-fish-recognition-output/v1', 512);
    expect(fn() => app(OpenAiResponsesAdapter::class)->generate(new AiModelCall($config, json_encode($profile, JSON_THROW_ON_ERROR), '{}', 2, str_repeat('a', 64), [new AiModelImage('photo_1', $projection)])))->toThrow(AiCallFailure::class);
    Http::assertNothingSent();
})->with(['task','contract','reference','extra']);
