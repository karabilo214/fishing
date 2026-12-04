<?php

declare(strict_types=1);

use App\Modules\Ai\Application\Generation\ModelAdapters;
use App\Modules\Ai\Application\Privacy\InputDisclosure;
use App\Modules\Ai\Infrastructure\Http\AiHttpTransport;
use App\Modules\Ai\Infrastructure\Http\AnthropicMessagesAdapter;
use App\Modules\Ai\Infrastructure\Http\OpenAiResponsesAdapter;
use App\Modules\Ai\Infrastructure\Http\ResponseLimitExceeded;
use App\Shared\Contracts\Ai\AiCallFailure;
use App\Shared\Contracts\Ai\AiContractDirection;
use App\Shared\Contracts\Ai\AiJsonContracts;
use App\Shared\Contracts\Ai\AiModelCall;
use App\Shared\Contracts\Ai\AiModelReplyStatus;
use App\Shared\Contracts\Ai\AiTaskConfiguration;
use App\Shared\Contracts\Ai\AiTaskType;
use GuzzleHttp\Psr7\Response as PsrResponse;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Client\Request;
use Illuminate\Support\Facades\Http;
use Tests\Support\AiContractFixture;

function httpAiCall(string $provider, float $timeout = 1.25, bool $raw = false): AiModelCall
{
    $task = AiTaskType::SessionSummary;
    $instruction = 'Synthetic transport test instruction.';
    $configuration = new AiTaskConfiguration(
        $task,
        'http/v1',
        'http-test',
        $provider,
        'synthetic-snapshot',
        true,
        4096,
        'http/v1',
        $instruction,
        hash('sha256', $instruction),
        'ai-input/v1',
        'ai-output/v2',
        1024,
    );
    $input = AiContractFixture::json(AiContractFixture::input($task));
    $wire = app(InputDisclosure::class)->prepare(app(AiJsonContracts::class)->input($configuration, $input))->json;
    return new AiModelCall($configuration, $raw ? $input : $wire, app(AiJsonContracts::class)->schema($task, AiContractDirection::Output, 'ai-output/v2'), $timeout, str_repeat('a', 64));
}

/** @return array<string, mixed> */
function openAiEnvelope(string $text = '{"ok":true}'): array
{
    return ['object' => 'response', 'status' => 'completed', 'model' => 'synthetic-snapshot', 'error' => null,
        'output' => [['type' => 'message', 'role' => 'assistant', 'status' => 'completed', 'content' => [['type' => 'output_text', 'text' => $text]]]],
        'usage' => ['input_tokens' => 10, 'output_tokens' => 4, 'input_tokens_details' => ['cached_tokens' => 8], 'output_tokens_details' => ['reasoning_tokens' => 2]]];
}

/** @return array<string, mixed> */
function anthropicEnvelope(string $text = '{"ok":true}'): array
{
    return ['type' => 'message', 'role' => 'assistant', 'model' => 'synthetic-snapshot', 'stop_reason' => 'end_turn',
        'content' => [['type' => 'text', 'text' => $text]], 'usage' => ['input_tokens' => 10, 'output_tokens' => 4, 'cache_creation_input_tokens' => 7, 'cache_read_input_tokens' => 8,
            'cache_creation' => ['ephemeral_1h_input_tokens' => 3, 'ephemeral_5m_input_tokens' => 4]]];
}

beforeEach(function (): void {
    config(['ai.providers.openai' => ['enabled' => true, 'api_key' => 'SYNTHETIC_OPENAI_KEY'],
        'ai.providers.anthropic' => ['enabled' => true, 'api_key' => 'SYNTHETIC_ANTHROPIC_KEY']]);
    Http::preventStrayRequests();
});

it('sends the exact registered model minimized text JSON mode and privacy settings to OpenAI', function (): void {
    Http::fake(['api.openai.com/*' => Http::response(openAiEnvelope(), 200, ['x-request-id' => 'req_01'])]);
    $call = httpAiCall('openai');
    $reply = app(OpenAiResponsesAdapter::class)->generate($call);
    expect($reply->json)->toBe('{"ok":true}')->and($reply->providerRequestId)->toBe('req_01')->and($reply->status)->toBe(AiModelReplyStatus::Complete)
        ->and($reply->usage->cost)->toBeNull();
    $meters = [];
    foreach ($reply->usage->units as $unit) {
        $meters[$unit->meter] = $unit->quantity;
    }
    expect($meters)->toBe(['input_tokens' => 10, 'output_tokens' => 4, 'cached_input_tokens' => 8, 'reasoning_tokens' => 2]);
    Http::assertSent(function (Request $request) use ($call): bool {
        $body = $request->data();
        return $request->url() === 'https://api.openai.com/v1/responses' && $request->hasHeader('Authorization', 'Bearer SYNTHETIC_OPENAI_KEY')
            && $request->hasHeader('X-Client-Request-Id', $call->idempotencyKey) && $body['model'] === 'synthetic-snapshot'
            && $body['input'][1]['content'] === $call->inputJson && str_contains($body['input'][0]['content'], $call->outputSchema)
            && $body['text']['format']['type'] === 'json_object' && $body['store'] === false && $body['stream'] === false
            && $body['background'] === false && $body['tools'] === [] && $body['max_output_tokens'] === 1024;
    });
    Http::assertSentCount(1);
});

it('sends the pinned Anthropic API version and keeps cache meters separate without deriving totals', function (): void {
    Http::fake(['api.anthropic.com/*' => Http::response(anthropicEnvelope(), 200, ['request-id' => 'req_02'])]);
    $call = httpAiCall('anthropic');
    $reply = app(AnthropicMessagesAdapter::class)->generate($call);
    expect($reply->json)->toBe('{"ok":true}')->and($reply->providerRequestId)->toBe('req_02')->and($reply->usage->cost)->toBeNull();
    $meters = [];
    foreach ($reply->usage->units as $unit) {
        $meters[$unit->meter] = $unit->quantity;
    }
    expect($meters)->toBe(['input_tokens' => 10, 'output_tokens' => 4, 'cache_creation_input_tokens' => 7, 'cache_read_input_tokens' => 8,
        'cache_creation_1h_input_tokens' => 3, 'cache_creation_5m_input_tokens' => 4]);
    Http::assertSent(fn(Request $request): bool => $request->hasHeader('x-api-key', 'SYNTHETIC_ANTHROPIC_KEY')
        && $request->hasHeader('anthropic-version', '2026-10-21')
        && $request['messages'][0]['content'] === $call->inputJson && $request['max_tokens'] === 1024 && $request['tools'] === []
        && ! array_key_exists('temperature', $request->data()) && ! array_key_exists('metadata', $request->data()));
    Http::assertSentCount(1);
});

it('keeps per-call timeout TLS redirect and size guards isolated from global HTTP configuration', function (): void {
    Http::globalOptions(['allow_redirects' => true, 'headers' => ['X-Global-Secret' => 'CANARY_GLOBAL']]);
    Http::globalRequestMiddleware(static fn($request) => $request->withHeader('X-Trace-Leak', 'CANARY_TRACE'));
    $seen = [];
    Http::fake(function (Request $request, array $options) use (&$seen) {
        $seen[] = $options;
        expect($request->hasHeader('X-Global-Secret'))->toBeFalse()->and($request->hasHeader('X-Trace-Leak'))->toBeFalse();
        return Http::response(openAiEnvelope());
    });
    app(OpenAiResponsesAdapter::class)->generate(httpAiCall('openai'));
    $options = $seen[0];
    expect($options['timeout'])->toBe(1.25)->and($options['connect_timeout'])->toBe(1.25)->and($options['allow_redirects'])->toBeFalse()
        ->and($options['verify'])->toBeTrue()->and($options['decode_content'])->toBeFalse()->and($options['debug'])->toBeFalse()
        ->and($options['_curl_retries'])->toBe(2)->and($options['curl'][CURLOPT_FRESH_CONNECT])->toBeTrue();
    expect(fn() => $options['on_headers'](new PsrResponse(200, ['Content-Length' => (string) (AiHttpTransport::MAX_RESPONSE_BYTES + 1)])))->toThrow(ResponseLimitExceeded::class);
    expect(fn() => $options['on_headers'](new PsrResponse(200, ['Content-Encoding' => 'gzip'])))->toThrow(ResponseLimitExceeded::class);
    expect(fn() => $options['progress'](0.0, (float) AiHttpTransport::MAX_RESPONSE_BYTES + 1, 0.0, 0.0))->toThrow(ResponseLimitExceeded::class);
    // The shared factory is restored after constructing the isolated builder.
    expect(Http::getGlobalMiddleware())->not->toBe([]);
});

it('rejects disabled missing or unsafe keys and raw inputs before HTTP', function (string $mode): void {
    if ($mode === 'raw') {
        $call = httpAiCall('openai', raw: true);
    } else {
        config(['ai.providers.openai' => ['enabled' => $mode !== 'disabled', 'api_key' => $mode === 'missing' ? '' : ($mode === 'unsafe' ? "KEY\r\nLEAK" : 'SYNTHETIC')]]);
        expect(app(ModelAdapters::class)->for('openai'))->toBeNull();
        $call = httpAiCall('openai');
    }
    expect(fn() => app(OpenAiResponsesAdapter::class)->generate($call))->toThrow(AiCallFailure::class);
    Http::assertNothingSent();
})->with(['disabled', 'missing', 'unsafe', 'raw']);

it('rejects invalid or sub-millisecond timeouts instead of turning them into an unbounded curl timeout', function (float $timeout): void {
    expect(fn() => app(OpenAiResponsesAdapter::class)->generate(httpAiCall('openai', $timeout)))->toThrow(AiCallFailure::class);
    Http::assertNothingSent();
})->with([0.0, 0.000001, -1.0, 46.0, INF, NAN]);

it('does not retry HTTP failures and distinguishes ambiguous client failures from transient failures', function (int $status, bool $fallback): void {
    Http::fake(['api.openai.com/*' => Http::response(['error' => ['message' => 'CANARY_PRIVATE_ERROR'], 'usage' => ['input_tokens' => 2]], $status, ['x-request-id' => 'req_error', 'Location' => 'https://example.invalid/steal'])]);
    try {
        app(OpenAiResponsesAdapter::class)->generate(httpAiCall('openai'));
        test()->fail('Expected an opaque call failure.');
    } catch (AiCallFailure $error) {
        expect($error->allowFallback)->toBe($fallback)->and($error->getMessage())->toBe('AI model call failed.')->and($error->getPrevious())->toBeNull()
            ->and($error->providerRequestId)->toBe('req_error')->and($error->usage->units[0]->quantity)->toBe(2);
    }
    Http::assertSentCount(1);
})->with([[302, false], [400, false], [401, false], [403, false], [409, false], [413, false], [408, true], [429, true], [500, true], [503, true]]);

it('sanitizes connection failures without retries and lets unexpected programming failures escape', function (): void {
    $calls = 0;
    Http::fake(function () use (&$calls): void {
        $calls++;
        if ($calls === 1) {
            throw new ConnectionException('CANARY_KEY_AND_PAYLOAD');
        }
        throw new LogicException('Programming fixture');
    });
    try {
        app(OpenAiResponsesAdapter::class)->generate(httpAiCall('openai'));
        test()->fail('Expected failure.');
    } catch (AiCallFailure $failure) {
        expect($failure->getMessage())->not->toContain('CANARY')->and($failure->getPrevious())->toBeNull()->and($calls)->toBe(1);
    }
    expect(fn() => app(OpenAiResponsesAdapter::class)->generate(httpAiCall('openai')))->toThrow(LogicException::class);
});

it('distinguishes unknown usage explicit zero and malformed meters without inventing money', function (mixed $usage, ?int $quantity): void {
    $body = openAiEnvelope();
    $body['usage'] = $usage;
    Http::fake(['*' => Http::response($body)]);
    $reply = app(OpenAiResponsesAdapter::class)->generate(httpAiCall('openai'));
    expect($reply->usage?->cost)->toBeNull();
    if ($quantity === null) {
        expect($reply->usage)->toBeNull();
    } else {
        expect($reply->usage->units[0]->quantity)->toBe($quantity)->and($reply->usage->units)->toHaveCount(1);
    }
})->with([[null, null], ['invalid', null], [['input_tokens' => 0, 'output_tokens' => '4', 'total_tokens' => -1, 'cost' => ['amount' => '0', 'currency' => 'USD']], 0]]);

it('handles explicit truncation and refuses unsupported continuations without publishing them', function (string $provider, string $reason, string $expected): void {
    if ($provider === 'openai') {
        $body = openAiEnvelope();
        $body['status'] = 'incomplete';
        $body['incomplete_details'] = ['reason' => $reason];
        $adapter = app(OpenAiResponsesAdapter::class);
    } else {
        $body = anthropicEnvelope();
        $body['stop_reason'] = $reason;
        $adapter = app(AnthropicMessagesAdapter::class);
    }
    Http::fake(['*' => Http::response($body)]);
    if ($expected === 'failure') {
        expect(fn() => $adapter->generate(httpAiCall($provider)))->toThrow(AiCallFailure::class);
    } else {
        expect($adapter->generate(httpAiCall($provider))->status->value)->toBe($expected);
    }
})->with([['openai', 'max_output_tokens', 'truncated'], ['openai', 'content_filter', 'refused'], ['openai', 'unknown', 'failure'],
    ['anthropic', 'max_tokens', 'truncated'], ['anthropic', 'model_context_window_exceeded', 'truncated'], ['anthropic', 'refusal', 'refused'],
    ['anthropic', 'pause_turn', 'failure'], ['anthropic', 'tool_use', 'failure'], ['anthropic', 'stop_sequence', 'failure']]);

it('bounds malformed compressed or oversized envelopes and never exposes their content', function (string $mode): void {
    $headers = ['Content-Type' => 'application/json'];
    $body = '{';
    if ($mode === 'size') {
        $body = str_repeat('x', AiHttpTransport::MAX_RESPONSE_BYTES + 1);
    } elseif ($mode === 'compression') {
        $body = json_encode(openAiEnvelope(), JSON_THROW_ON_ERROR);
        $headers['Content-Encoding'] = 'gzip';
    } elseif ($mode === 'html') {
        $body = 'CANARY_PRIVATE_HTML';
        $headers['Content-Type'] = 'text/html';
    }
    Http::fake(['*' => Http::response($body, 200, $headers)]);
    expect(fn() => app(OpenAiResponsesAdapter::class)->generate(httpAiCall('openai')))->toThrow(AiCallFailure::class);
    Http::assertSentCount(1);
})->with(['json', 'size', 'compression', 'html']);

it('prioritizes explicit refusal over unsupported blocks or envelope errors', function (string $provider): void {
    if ($provider === 'openai') {
        $body = openAiEnvelope();
        array_unshift($body['output'], ['type' => 'function_call', 'name' => 'unexpected']);
        $body['output'][1]['content'] = [['type' => 'refusal', 'refusal' => 'CANARY_PRIVATE_REFUSAL']];
        $adapter = app(OpenAiResponsesAdapter::class);
    } else {
        $body = anthropicEnvelope();
        $body['stop_details'] = ['type' => 'refusal', 'explanation' => 'CANARY_PRIVATE_REFUSAL'];
        $adapter = app(AnthropicMessagesAdapter::class);
    }
    Http::fake(['*' => Http::response($body, 500)]);
    $reply = $adapter->generate(httpAiCall($provider));
    expect($reply->status)->toBe(AiModelReplyStatus::Refused)->and($reply->json)->toBe('')->and($reply->usage)->not->toBeNull();
})->with(['openai', 'anthropic']);

it('prevents the pinned Guzzle rewind path from replaying a failed paid POST', function (): void {
    $options = [];
    Http::fake(function (Request $request, array $opts) use (&$options) {
        $options = $opts;
        return Http::response(openAiEnvelope());
    });
    app(OpenAiResponsesAdapter::class)->generate(httpAiCall('openai'));
    // Exercise Guzzle itself without curl_exec or network. The control proves the retry path is reached.
    foreach ([0 => 1, $options['_curl_retries'] => 0] as $counter => $expectedReplays) {
        $factory = new GuzzleHttp\Handler\CurlFactory(0);
        $handle = $factory->create(new GuzzleHttp\Psr7\Request('POST', 'https://api.openai.com/v1/responses', [], '{}'), ['_curl_retries' => $counter]);
        $handle->errno = 65;
        $replays = 0;
        $promise = GuzzleHttp\Handler\CurlFactory::finish(static function () use (&$replays) {
            $replays++;
            return GuzzleHttp\Promise\Create::promiseFor(new PsrResponse());
        }, $handle, $factory);
        expect($replays)->toBe($expectedReplays)->and($promise->getState())->toBe($expectedReplays === 0 ? 'rejected' : 'fulfilled');
    }
});

it('joins only answer text and discards reasoning blocks and unsafe request IDs', function (string $provider): void {
    if ($provider === 'openai') {
        $body = openAiEnvelope();
        $body['output'] = [['type' => 'reasoning', 'encrypted_content' => 'CANARY_REASONING'], ['type' => 'message', 'role' => 'assistant',
            'content' => [['type' => 'output_text', 'text' => '{"ok":'], ['type' => 'output_text', 'text' => 'true}']]]];
        $adapter = app(OpenAiResponsesAdapter::class);
        $header = 'x-request-id';
    } else {
        $body = anthropicEnvelope();
        $body['content'] = [['type' => 'thinking', 'thinking' => 'CANARY_REASONING'], ['type' => 'redacted_thinking', 'data' => 'CANARY_ENCRYPTED'],
            ['type' => 'text', 'text' => '{"ok":'], ['type' => 'text', 'text' => 'true}']];
        $adapter = app(AnthropicMessagesAdapter::class);
        $header = 'request-id';
    }
    Http::fake(['*' => Http::response($body, 200, [$header => 'private@example.invalid'])]);
    $reply = $adapter->generate(httpAiCall($provider));
    expect($reply->json)->toBe('{"ok":true}')->not->toContain('CANARY')->and($reply->providerRequestId)->toBeNull();
})->with(['openai', 'anthropic']);

it('uses a separate history transport revision and explains the negative-experience proxy', function (string $provider, string $adapterClass, string $revision): void {
    $base = httpAiCall($provider)->configuration;
    $configuration = new AiTaskConfiguration(
        AiTaskType::DailyRecommendation,
        $base->version,
        $base->modelKey,
        $provider,
        $base->remoteModel,
        false,
        $base->modelMaxOutputTokens,
        $base->instructionVersion,
        $base->instruction,
        $base->instructionSha256,
        App\Shared\Contracts\FishingHistory\PersonalHistory::INPUT_VERSION,
        'ai-output/v2',
        $base->maxOutputTokens,
    );
    $input = AiContractFixture::input();
    $input['schema_version'] = App\Shared\Contracts\FishingHistory\PersonalHistory::INPUT_VERSION;
    $wire = app(InputDisclosure::class)->prepare(app(AiJsonContracts::class)->input($configuration, AiContractFixture::json($input)))->json;
    $call = new AiModelCall($configuration, $wire, app(AiJsonContracts::class)->schema(AiTaskType::DailyRecommendation, AiContractDirection::Output, 'ai-output/v2'), 1.25, str_repeat('b', 64));
    expect(app($adapterClass)->revisionFor($configuration))->toBe($revision);
    $instruction = App\Modules\Ai\Infrastructure\Http\TransportPrompt::instruction($call, $provider);
    expect($instruction)->toContain('does not prove zero catch', 'historical forecasts, not measurements');
    $legacyWire = json_decode($wire, true);
    $legacyWire['schema_version'] = InputDisclosure::VERSION;
    $mismatch = new AiModelCall($configuration, json_encode($legacyWire, JSON_THROW_ON_ERROR), $call->outputSchema, 1.25, str_repeat('b', 64));
    expect(fn() => App\Modules\Ai\Infrastructure\Http\TransportPrompt::instruction($mismatch, $provider))->toThrow(AiCallFailure::class);
    Http::assertNothingSent();
})->with([
    ['openai', OpenAiResponsesAdapter::class, 'openai-responses/v3-history'],
    ['anthropic', AnthropicMessagesAdapter::class, 'anthropic-messages/v3-history'],
]);

it('pins the no-bite transport and excludes private session metadata', function (string $provider, string $adapterClass, string $revision): void {
    $base = httpAiCall($provider)->configuration;
    $configuration = new AiTaskConfiguration(
        AiTaskType::NoBiteAnalysis,
        $base->version,
        $base->modelKey,
        $provider,
        $base->remoteModel,
        false,
        $base->modelMaxOutputTokens,
        $base->instructionVersion,
        $base->instruction,
        $base->instructionSha256,
        App\Shared\Contracts\FishingHistory\ActiveFishingAdvice::INPUT,
        'ai-output/v2',
        $base->maxOutputTokens,
    );
    $input = AiContractFixture::input(AiTaskType::NoBiteAnalysis);
    $input['schema_version'] = App\Shared\Contracts\FishingHistory\ActiveFishingAdvice::INPUT;
    $input['request_context_digest'] = str_repeat('b', 64);
    $input['session_reference'] = ['id' => AiContractFixture::ID, 'revision' => str_repeat('a', 64)];
    $input['facts']['sections']['session'] = ['status' => 'available', 'data' => ['elapsed_seconds' => 3600, 'registered_bite_marks' => 0,
        'registered_catch_marks' => 1, 'bait_change_marks' => 0, 'point_change_marks' => 0, 'method' => null, 'target_species' => null,
        'recording_completeness' => 'unknown', 'applied_tactics_known' => false, 'notes' => 'PRIVATE_SESSION_CANARY', 'latitude' => 61.12],
        'sources' => [['id' => 'user_reported_active_session']], 'reason' => null, 'expires_at' => null, 'stale' => false];
    $wire = app(InputDisclosure::class)->prepare(app(AiJsonContracts::class)->input($configuration, AiContractFixture::json($input)))->json;
    expect($wire)->not->toContain(AiContractFixture::ID, 'PRIVATE_SESSION_CANARY', 'latitude', 'session_reference');
    $call = new AiModelCall($configuration, $wire, app(AiJsonContracts::class)->schema(AiTaskType::NoBiteAnalysis, AiContractDirection::Output, 'ai-output/v2'), 1.25, str_repeat('b', 64));
    expect(app($adapterClass)->revisionFor($configuration))->toBe($revision)
        ->and(App\Modules\Ai\Infrastructure\Http\TransportPrompt::instruction($call, $provider))->toContain('Which tactics were applied is unknown');
    Http::assertNothingSent();
})->with([
    ['openai', OpenAiResponsesAdapter::class, 'openai-responses/v4-no-bite'],
    ['anthropic', AnthropicMessagesAdapter::class, 'anthropic-messages/v4-no-bite'],
]);
