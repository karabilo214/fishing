<?php

declare(strict_types=1);

namespace App\Modules\Tackle\Http\Resources;

use App\Modules\Tackle\Domain\TackleRecord;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** @mixin TackleRecord */
final class TackleResource extends JsonResource
{
    /** @return array{id:string,version:int,category:string,name:string,type:?string,color:?string,length_m:?float,weight_kg:?float,working_depth_m:array{min:float,max:float}|null,size:?string,material:?string,manufacturer:?string,model:?string,notes:?string,quantity:int,available:bool,archived:bool,photo_ids:list<string>,created_at:string,updated_at:string} */
    public function toArray(Request $request): array
    {
        /** @var array{id:string,version:int,category:string,name:string,type:?string,color:?string,length_m:?float,weight_kg:?float,working_depth_m:array{min:float,max:float}|null,size:?string,material:?string,manufacturer:?string,model:?string,notes:?string,quantity:int,available:bool,archived:bool,photo_ids:list<string>,created_at:string,updated_at:string} $data */
        $data = $this->data;
        return $data;
    }
}
