<?php

declare(strict_types=1);

namespace Tests\Support;

use Illuminate\Testing\TestResponse;
use Opis\JsonSchema\Errors\ErrorFormatter;
use Opis\JsonSchema\Validator;
use PHPUnit\Framework\Assert;
use stdClass;

final class OpenApiContract
{
    public static function assertResponse(TestResponse $response, string $method, string $path, string $documentName = 'openapi.json'): void
    {
        $document = json_decode(file_get_contents(dirname(__DIR__, 2) . '/' . $documentName), flags: JSON_THROW_ON_ERROR);
        $operation = $document->paths->{$path}->{strtolower($method)} ?? null;
        Assert::assertInstanceOf(stdClass::class, $operation, "Undocumented operation: {$method} {$path}");
        $status = (string) $response->getStatusCode();
        $definition = $operation->responses->{$status} ?? ($response->getStatusCode() >= 400 ? ($operation->responses->default ?? null) : null);
        Assert::assertInstanceOf(stdClass::class, $definition, "Undocumented response: {$method} {$path} {$status}");
        if (isset($definition->{'$ref'})) {
            $name = basename($definition->{'$ref'});
            $definition = $document->components->responses->{$name};
        }

        if (! isset($definition->content)) {
            Assert::assertSame('', $response->getContent(), 'A response without content must have an empty body.');

            return;
        }

        $mediaType = trim(explode(';', $response->headers->get('Content-Type', ''))[0]);
        $schema = $definition->content->{$mediaType}->schema ?? null;
        Assert::assertInstanceOf(stdClass::class, $schema, "Undocumented media type: {$mediaType}");
        if (! str_contains($mediaType, 'json')) {
            // A file (e.g. image/webp): documented media type and a non-empty body suffice.
            Assert::assertNotSame('', $response->getContent(), "Empty {$mediaType} body.");

            return;
        }
        $root = (object) [
            '$schema' => 'https://json-schema.org/draft/2020-12/schema',
            'components' => $document->components,
            'allOf' => [$schema],
        ];
        $body = $response->getContent();
        if ($response->headers->get('Content-Encoding') === 'gzip') {
            $body = gzdecode($body);
            Assert::assertIsString($body, 'Invalid gzip-encoded JSON response.');
        }
        $result = (new Validator())->validate(json_decode($body, flags: JSON_THROW_ON_ERROR), $root);
        $error = $result->error();
        Assert::assertTrue($result->isValid(), $error === null ? '' : json_encode((new ErrorFormatter())->format($error), JSON_THROW_ON_ERROR));
        if ($response->getStatusCode() >= 400) {
            $response->assertJsonPath('status', $response->getStatusCode());
        }
    }
}
