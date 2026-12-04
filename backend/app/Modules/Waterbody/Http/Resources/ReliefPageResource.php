<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Resources;

use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

final class ReliefPageResource extends JsonResource
{
    /** @param array<string,mixed> $page */
    public function __construct(private readonly array $page)
    {
        parent::__construct($page);
    }

    /** @return array<string,mixed> */
    public function toArray(Request $request): array
    {
        return [
            'schema_version' => 'measured-relief-page/v1',
            /** @var string */
            'waterbody_id' => $this->page['waterbody_id'],
            /** @var string */
            'dataset_id' => $this->page['dataset_id'],
            /** @var string */
            'scope_key' => $this->page['scope_key'],
            /** @var array<string,mixed>|null */
            'scope' => $this->page['scope'],
            'not_for_navigation' => true,
            /** @var 'current'|'not_built'|'stale'|'provider_disabled'|'unsupported_source'|'unavailable'|'delivery_too_large'|'revision_changed' */
            'status' => $this->page['status'],
            /** @var string|null */
            'revision' => $this->page['revision'],
            /** @var string|null */
            'built_at' => $this->page['built_at'],
            /** @var int */
            'offset' => $this->page['offset'],
            /** @var int|null */
            'next_offset' => $this->page['next_offset'],
            /** @var int|null */
            'total_features' => $this->page['total_features'],
            /** @var array<string,mixed>|null */
            'manifest' => $this->page['manifest'],
            /** @var list<array<string,mixed>> */
            'features' => $this->page['features'],
        ];
    }

    public function withResponse(Request $request, JsonResponse $response): void
    {
        $response->headers->set('Cache-Control', 'no-store');
    }
}
