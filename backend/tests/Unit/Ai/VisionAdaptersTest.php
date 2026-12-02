<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Privacy\InputDisclosure;
use App\Modules\Ai\Infrastructure\Http\AnthropicMessagesAdapter;
use App\Modules\Ai\Infrastructure\Http\OpenAiResponsesAdapter;
use App\Modules\Media\Application\AiPhotoProjector;
use App\Shared\Contracts\Ai\AiCallFailure;
use App\Shared\Contracts\Ai\AiModelCall;
use App\Shared\Contracts\Ai\AiModelImage;
use App\Shared\Contracts\Ai\AiTaskConfiguration;
use App\Shared\Contracts\Ai\AiTaskType;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

pest()->extend(TestCase::class);

function visionConfig(string $provider, AiTaskType $task = AiTaskType::TackleRecognition): AiTaskConfiguration
{
    return new AiTaskConfiguration($task, 'fixture/v1', 'synthetic-model', $provider, 'synthetic-snapshot', true, 4096, 'fixture/v1', 'Synthetic instruction.', hash('sha256', 'Synthetic instruction.'), 'ai-tackle-recognition-input/v1', 'ai-tackle-recognition-output/v1', 512);
}
function visionImages(): array
{
    $image = imagecreatetruecolor(4, 2);
    ob_start();
    imagejpeg($image);
    $bytes = (string) ob_get_clean();
    return [new AiModelImage('photo_1', (new AiPhotoProjector())->render($bytes, 'image/jpeg', hash('sha256', $bytes), 4, 2))];
}

it('sends only in-memory data-URL or base64 images through the selected vision wire', function (string $provider): void {
    config(['ai.providers.' . $provider => ['enabled' => true, 'api_key' => 'SYNTHETIC_TEST_KEY']]);
    Http::preventStrayRequests();
    $response = $provider === 'openai' ? ['object' => 'response', 'status' => 'completed', 'output' => [['type' => 'message', 'role' => 'assistant', 'content' => [['type' => 'output_text', 'text' => '{}']]]]] : ['type' => 'message', 'role' => 'assistant', 'content' => [['type' => 'text', 'text' => '{}']], 'stop_reason' => 'end_turn'];
    $captured = null;
    Http::fake(['api.' . $provider . '.com/*' => function ($request) use (&$captured, $response) {
        expect($request->toPsrRequest()->getBody()->getMetadata('uri'))->toBe('php://memory');
        $captured = $request->data();
        return Http::response($response);
    }]);
    $input = json_encode(['schema_version' => InputDisclosure::VISION_VERSION, 'task_type' => 'TACKLE_RECOGNITION', 'language' => 'en', 'photos' => [['id' => 'photo_1', 'media_type' => 'image/jpeg']]], JSON_THROW_ON_ERROR);
    $images = visionImages();
    $adapter = app($provider === 'openai' ? OpenAiResponsesAdapter::class : AnthropicMessagesAdapter::class);
    $adapter->generate(new AiModelCall(visionConfig($provider), $input, '{}', 2, str_repeat('a', 64), $images));
    Http::assertSentCount(1);
    if ($provider === 'openai') {
        expect($captured['input'][1]['content'][1]['image_url'])->toBe('data:image/jpeg;base64,' . base64_encode($images[0]->projection->bytes));
    } else {
        expect($captured['messages'][0]['content'][1]['source'])->toBe(['type' => 'base64', 'media_type' => 'image/jpeg', 'data' => base64_encode($images[0]->projection->bytes)]);
    }
})->with(['openai', 'anthropic']);

it('rejects a forged non-recognition vision profile before HTTP even with an image-capable model', function (): void {
    config(['ai.providers.openai' => ['enabled' => true, 'api_key' => 'SYNTHETIC_TEST_KEY']]);
    Http::preventStrayRequests();
    $input = json_encode(['schema_version' => InputDisclosure::VISION_VERSION, 'task_type' => 'DAILY_RECOMMENDATION', 'photos' => [['id' => 'photo_1', 'media_type' => 'image/jpeg']]], JSON_THROW_ON_ERROR);
    try {
        app(OpenAiResponsesAdapter::class)->generate(new AiModelCall(visionConfig('openai', AiTaskType::DailyRecommendation), $input, '{}', 2, str_repeat('a', 64), visionImages()));
        $this->fail('Forged vision profile was sent.');
    } catch (AiCallFailure) {
        Http::assertNothingSent();
    }
});

it('preserves an actual ranking text-only adapter request without images', function (): void {
    config(['ai.providers.openai' => ['enabled' => true, 'api_key' => 'SYNTHETIC_TEST_KEY']]);
    Http::preventStrayRequests();
    Http::fake(['api.openai.com/*' => Http::response(['object' => 'response', 'status' => 'completed', 'output' => [['type' => 'message', 'role' => 'assistant', 'content' => [['type' => 'output_text', 'text' => '{}']]]]])]);
    $c = new AiTaskConfiguration(AiTaskType::WaterbodyAnalysis, 'fixture/v1', 'synthetic-model', 'openai', 'synthetic-snapshot', false, 4096, 'fixture/v1', 'Synthetic instruction.', hash('sha256', 'Synthetic instruction.'), 'ai-ranking-input/v1', 'ai-ranking-output/v1', 512);
    $json = json_encode(['schema_version' => InputDisclosure::RANKING_VERSION, 'task_type' => 'WATERBODY_ANALYSIS'], JSON_THROW_ON_ERROR);
    app(OpenAiResponsesAdapter::class)->generate(new AiModelCall($c, $json, '{}', 2, str_repeat('a', 64)));
    Http::assertSentCount(1);
    Http::assertSent(fn($request): bool => $request['input'][1]['content'] === $json);
});

it('keeps image requests larger than two MiB in an explicit memory stream with exact JSON bytes', function (): void {
    Http::preventStrayRequests();
    $payload = ['model' => 'synthetic', 'input' => [['type' => 'input_image', 'image_url' => 'data:image/jpeg;base64,' . str_repeat('A', 3 * 1024 * 1024)]]];
    $observed = false;
    Http::fake(['api.openai.com/*' => function ($request) use ($payload, &$observed) {
        expect($request->toPsrRequest()->getBody()->getMetadata('uri'))->toBe('php://memory');
        expect(strlen($request->body()))->toBeGreaterThan(2 * 1024 * 1024);
        expect($request->data())->toBe($payload);
        $observed = true;
        return Http::response(['status' => 'synthetic'], 200);
    }]);
    app(App\Modules\Ai\Infrastructure\Http\AiHttpTransport::class)->post('https://api.openai.com/v1/responses', [], $payload, 2, 'x-request-id', true);
    expect($observed)->toBeTrue();
    Http::assertSentCount(1);
});

it('treats HTTP 408 as uncertain only for vision and preserves text fallback classification', function (string $provider, bool $vision): void {
    config(['ai.providers.' . $provider => ['enabled' => true, 'api_key' => 'SYNTHETIC_TEST_KEY']]);
    Http::preventStrayRequests();
    Http::fake(['api.' . $provider . '.com/*' => Http::response(['synthetic' => 'timeout'], 408)]);
    $configuration = $vision ? visionConfig($provider) : new AiTaskConfiguration(AiTaskType::SessionSummary, 'fixture/v1', 'synthetic-model', $provider, 'synthetic-snapshot', false, 4096, 'fixture/v1', 'Synthetic instruction.', hash('sha256', 'Synthetic instruction.'), 'ai-input/v1', 'ai-output/v2', 512);
    $input = $vision
        ? ['schema_version' => InputDisclosure::VISION_VERSION, 'task_type' => 'TACKLE_RECOGNITION', 'language' => 'en', 'photos' => [['id' => 'photo_1', 'media_type' => 'image/jpeg']]]
        : ['schema_version' => InputDisclosure::VERSION, 'task_type' => 'SESSION_SUMMARY'];
    $adapter = app($provider === 'openai' ? OpenAiResponsesAdapter::class : AnthropicMessagesAdapter::class);
    try {
        $adapter->generate(new AiModelCall($configuration, json_encode($input, JSON_THROW_ON_ERROR), '{}', 2, str_repeat('a', 64), $vision ? visionImages() : []));
        $this->fail('HTTP 408 must not be accepted as a model answer.');
    } catch (AiCallFailure $failure) {
        expect($failure->ambiguous)->toBe($vision)->and($failure->allowFallback)->toBeTrue();
    }
    Http::assertSentCount(1);
})->with([['openai', true], ['anthropic', true], ['openai', false], ['anthropic', false]]);
