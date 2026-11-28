<?php

declare(strict_types=1);

namespace App\Shared\Infrastructure\Operations;

use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * @property Operation $resource
 */
final class OperationResource extends JsonResource
{
    public function __construct(Operation $operation)
    {
        parent::__construct($operation);
    }

    /**
     * 202 Accepted with a Location header pointing to the status endpoint.
     */
    public static function accepted(Operation $operation): JsonResponse
    {
        return (new self($operation))->response()
            ->setStatusCode(202)
            ->header('Location', '/api/v1/operations/' . $operation->id);
    }

    /**
     * @return array<string, mixed>
     */
    public function toArray(Request $request): array
    {
        $operation = $this->resource;

        return [
            'id' => $operation->id,
            'type' => $operation->type,
            'status' => $operation->status->value,
            'result' => $operation->result,
            'error' => $operation->error,
            'created_at' => $operation->created_at->format(DATE_ATOM),
            'finished_at' => $operation->finished_at?->format(DATE_ATOM),
        ];
    }
}
