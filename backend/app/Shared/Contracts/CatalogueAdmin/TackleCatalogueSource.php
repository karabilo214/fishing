<?php

declare(strict_types=1);

namespace App\Shared\Contracts\CatalogueAdmin;

interface TackleCatalogueSource
{
    /** @return array{schema_version:string,data:list<array{id:string,labels:array{en:string,de:string,ru:string,uk:string}}>,fields:list<array{key:string,type:string,required:bool,unit?:string}>} */
    public function get(): array;
}
