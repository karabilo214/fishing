<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Http;

use Dedoc\Scramble\Support\Generator\OpenApi;
use Dedoc\Scramble\Support\Generator\Reference;
use Dedoc\Scramble\Support\Generator\Response;
use Dedoc\Scramble\Support\Generator\Schema;
use Dedoc\Scramble\Support\Generator\Types\ArrayType;
use Dedoc\Scramble\Support\Generator\Types\IntegerType;
use Dedoc\Scramble\Support\Generator\Types\ObjectType;
use Dedoc\Scramble\Support\Generator\Types\StringType;

/** Documents the shared exception renderer instead of Laravel's default errors. */
final class ProblemDetailsDocumentation
{
    public function __invoke(OpenApi $document): void
    {
        $messages = new ArrayType();
        $messages->items = new StringType();
        $errors = new ObjectType();
        $errors->additionalProperties = $messages;
        $status = new IntegerType();
        $status->min = 400;
        $status->max = 599;
        $problem = new ObjectType();
        $problem->properties = [
            'type' => new StringType(),
            'title' => new StringType(),
            'status' => $status,
            'detail' => new StringType(),
            'instance' => new StringType(),
            'code' => new StringType(),
            'request_id' => new StringType(),
            'errors' => $errors,
        ];
        $problem->required = ['type', 'title', 'status', 'instance', 'code', 'request_id'];
        $definition = new Schema();
        $definition->type = $problem;
        $schema = $document->components->addSchema('ProblemDetails', $definition);

        foreach ($document->paths as $path) {
            foreach ($path->operations as $operation) {
                foreach ($operation->responses ?? [] as $entry) {
                    $response = $entry instanceof Reference ? $entry->resolve() : $entry;
                    if ($response instanceof Response && is_numeric($response->code) && (int) $response->code >= 400) {
                        $response->content = [];
                        $response->setContent(ProblemDetailsRenderer::CONTENT_TYPE, $schema);
                    }
                }

                // Domain exceptions and middleware can return errors not inferred from a controller.
                $operation->addResponse(Response::make('default')
                    ->setDescription('Error response (RFC 9457). The status member matches the HTTP status code.')
                    ->setContent(ProblemDetailsRenderer::CONTENT_TYPE, $schema));
            }
        }
    }
}
