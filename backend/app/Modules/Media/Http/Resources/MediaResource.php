<?php

declare(strict_types=1);

namespace App\Modules\Media\Http\Resources;

use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** @mixin \App\Modules\Media\Domain\MediaRecord */
final class MediaResource extends JsonResource
{
    /** @return array{id:string,purpose:string,visibility:string,version:string,upload_manifest:array{purpose:string,processed_sha256:string,thumbnail_sha256:string},created_at:string,updated_at:string,variants:list<array{variant:string,mime_type:string,bytes:string,width:int,height:int,sha256:string}>} */
    public function toArray(Request $request): array
    {
        /** @var array{id:string,purpose:string,visibility:string,version:string,upload_manifest:array{purpose:string,processed_sha256:string,thumbnail_sha256:string},created_at:string,updated_at:string,variants:list<array{variant:string,mime_type:string,bytes:string,width:int,height:int,sha256:string}>} $record */
        $record = $this->data;
        return $record;
    }
}
