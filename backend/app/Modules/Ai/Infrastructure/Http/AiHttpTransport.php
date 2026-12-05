<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Http;

use App\Shared\Contracts\Ai\AiCallFailure;
use App\Shared\Contracts\Providers\ProviderCircuit;
use Closure;
use GuzzleHttp\Exception\GuzzleException;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Client\Factory;
use Illuminate\Http\Client\PendingRequest;
use Illuminate\Http\Client\Response;
use JsonException;
use Psr\Http\Message\ResponseInterface;
use SensitiveParameter;
use stdClass;
use Throwable;

final readonly class AiHttpTransport
{
    public const int MAX_RESPONSE_BYTES = 4 * 1024 * 1024;
    public function __construct(private Factory $http, private ProviderCircuit $circuit) {}

    /**
     * @param array<string, string> $headers
     * @param array<string, mixed> $payload
     */
    public function post(string $url, #[SensitiveParameter] array $headers, #[SensitiveParameter] array $payload, float $timeout, string $requestIdHeader, bool $privateImageBody = false): ProviderEnvelope
    {
        if (! in_array($url, ['https://api.openai.com/v1/responses', 'https://api.anthropic.com/v1/messages'], true)
            || ! is_finite($timeout) || $timeout < 0.001 || $timeout > 45) {
            throw new AiCallFailure(allowFallback: false, dispatched: false);
        }
        $sink = fopen('php://memory', 'w+b');
        if ($sink === false) {
            throw new AiCallFailure(allowFallback: false, dispatched: false);
        }
        $provider = str_starts_with($url, 'https://api.openai.com/') ? 'ai:openai' : 'ai:anthropic';
        $requestBody = null;
        try {
            // Snapshot a builder without global middleware/options; restore the shared factory before I/O.
            $request = $this->http->withoutGlobalConfiguration(fn(): PendingRequest => $this->http->acceptJson()->asJson()
                ->withHeaders($headers + ['Accept-Encoding' => 'identity'])
                ->timeout($timeout)->connectTimeout(min(5.0, $timeout))->withOptions([
                    'allow_redirects' => false, 'http_errors' => false, 'debug' => false, 'verify' => true,
                    'decode_content' => false, 'expect' => false, 'version' => '1.1', 'sink' => $sink,
                    // Exhaust Guzzle's pinned CurlFactory rewind retry counter; Laravel retry() is never used.
                    '_curl_retries' => 2, 'curl' => [CURLOPT_FRESH_CONNECT => true, CURLOPT_FORBID_REUSE => true],
                    'on_headers' => static function (ResponseInterface $response): void {
                        $length = $response->getHeaderLine('Content-Length');
                        $encoding = strtolower(trim($response->getHeaderLine('Content-Encoding')));
                        if (($length !== '' && (! ctype_digit($length) || (float) $length > self::MAX_RESPONSE_BYTES))
                            || ! in_array($encoding, ['', 'identity'], true)) {
                            throw new ResponseLimitExceeded();
                        }
                    },
                    'progress' => static function (float $total, float $downloaded, float $uploadTotal, float $uploaded): void {
                        if ($downloaded > self::MAX_RESPONSE_BYTES || $total > self::MAX_RESPONSE_BYTES) {
                            throw new ResponseLimitExceeded();
                        }
                    },
                ]));
            if ($privateImageBody) {
                $requestBody = fopen('php://memory', 'w+b');
                if ($requestBody === false) {
                    throw new AiCallFailure(allowFallback: false, dispatched: false);
                }
                $json = json_encode($payload, JSON_THROW_ON_ERROR);
                // One bounded 8 MiB projection plus existing 2 MiB text/schema bounds and JSON encoding.
                if (strlen($json) > 16 * 1024 * 1024 || fwrite($requestBody, $json) !== strlen($json)) {
                    throw new AiCallFailure(allowFallback: false, dispatched: false);
                }
                unset($json);
                rewind($requestBody);
                $request = $request->withBody(new \GuzzleHttp\Psr7\Stream($requestBody), 'application/json');
                $response = $this->dispatch($provider, fn(): Response => $request->send('POST', $url));
            } else {
                $response = $this->dispatch($provider, fn(): Response => $request->post($url, $payload));
            }
            $id = $response->header($requestIdHeader);
            $id = preg_match('/^[a-zA-Z0-9._:-]{1,256}$/D', $id) ? $id : null;
            $stream = $response->toPsrResponse()->getBody();
            if ($stream->isSeekable()) {
                $stream->rewind();
            }
            $body = $stream->read(self::MAX_RESPONSE_BYTES + 1);
            if (! in_array(strtolower(trim($response->header('Content-Encoding'))), ['', 'identity'], true)
                || strlen($body) > self::MAX_RESPONSE_BYTES || ! $stream->eof()
                || ! preg_match('~^application/(?:[a-z0-9.+-]+\+)?json(?:\s*;|$)~i', $response->header('Content-Type'))) {
                return new ProviderEnvelope($response->status(), null, $id);
            }
            try {
                $decoded = json_decode($body, depth: 64, flags: JSON_THROW_ON_ERROR);
            } catch (JsonException) {
                $decoded = null;
            }
            return new ProviderEnvelope($response->status(), $decoded instanceof stdClass ? $decoded : null, $id);
        } finally {
            if (is_resource($requestBody)) {
                fclose($requestBody);
            }
            fclose($sink);
        }
    }

    /** @param Closure(): Response $send */
    private function dispatch(string $provider, Closure $send): Response
    {
        try {
            $allowed = $this->circuit->allows($provider);
        } catch (Throwable) {
            $allowed = false;
        }
        if (! $allowed) {
            throw new AiCallFailure(dispatched: false);
        }

        try {
            $response = $send();
        } catch (ConnectionException|GuzzleException|ResponseLimitExceeded) {
            $this->observe($provider, false);
            throw new AiCallFailure(ambiguous: true);
        }
        $status = $response->status();
        $this->observe($provider, $status < 500 && ! in_array($status, [401, 403, 408, 429], true));

        return $response;
    }

    private function observe(string $provider, bool $successful): void
    {
        try {
            if ($successful) {
                $this->circuit->success($provider);
            } else {
                $this->circuit->failure($provider);
            }
        } catch (Throwable) {
            // The gateway must still settle the real response after transport.
        }
    }
}
