<?php

declare(strict_types=1);

namespace App\Modules\Ai\Infrastructure\Http;

use App\Shared\Contracts\Ai\AiCallFailure;
use GuzzleHttp\Exception\GuzzleException;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Client\Factory;
use Illuminate\Http\Client\PendingRequest;
use JsonException;
use Psr\Http\Message\ResponseInterface;
use SensitiveParameter;
use stdClass;

final readonly class AiHttpTransport
{
    public const int MAX_RESPONSE_BYTES = 4 * 1024 * 1024;
    public function __construct(private Factory $http) {}

    /**
     * @param array<string, string> $headers
     * @param array<string, mixed> $payload
     */
    public function post(string $url, #[SensitiveParameter] array $headers, #[SensitiveParameter] array $payload, float $timeout, string $requestIdHeader, bool $privateImageBody = false): ProviderEnvelope
    {
        if (! in_array($url, ['https://api.openai.com/v1/responses', 'https://api.anthropic.com/v1/messages'], true)
            || ! is_finite($timeout) || $timeout < 0.001 || $timeout > 45) {
            throw new AiCallFailure(allowFallback: false);
        }
        $sink = fopen('php://memory', 'w+b');
        if ($sink === false) {
            throw new AiCallFailure(allowFallback: false);
        }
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
                    throw new AiCallFailure(allowFallback: false);
                }
                $json = json_encode($payload, JSON_THROW_ON_ERROR);
                // One bounded 8 MiB projection plus existing 2 MiB text/schema bounds and JSON encoding.
                if (strlen($json) > 16 * 1024 * 1024 || fwrite($requestBody, $json) !== strlen($json)) {
                    throw new AiCallFailure(allowFallback: false);
                }
                unset($json);
                rewind($requestBody);
                $response = $request->withBody(new \GuzzleHttp\Psr7\Stream($requestBody), 'application/json')->send('POST', $url);
            } else {
                $response = $request->post($url, $payload);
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
        } catch (ConnectionException|GuzzleException|ResponseLimitExceeded) {
            throw new AiCallFailure(ambiguous: true);
        } finally {
            if (is_resource($requestBody)) {
                fclose($requestBody);
            }
            fclose($sink);
        }
    }
}
