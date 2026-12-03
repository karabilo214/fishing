<?php

declare(strict_types=1);

namespace App\Modules\Tackle\Application;

use App\Modules\Tackle\Domain\Catalogue;
use Illuminate\Database\ConnectionInterface;
use stdClass;

final readonly class TackleCatalogue implements \App\Shared\Contracts\CatalogueAdmin\TackleCatalogueSource
{
    public function __construct(private ConnectionInterface $db) {}

    /** @return array{schema_version:string,data:list<array{id:string,labels:array{en:string,de:string,ru:string,uk:string}}>,fields:list<array{key:string,type:string,required:bool,unit?:string}>} */
    public function get(): array
    {
        $data = [];
        foreach ($this->db->table('tackle_categories')->orderBy('position')->get() as $row) {
            /** @var stdClass&object{id:string,labels:string} $row */
            /** @var array{en:string,de:string,ru:string,uk:string} $labels */
            $labels = json_decode($row->labels, true, flags: JSON_THROW_ON_ERROR);
            $data[] = ['id' => $row->id, 'labels' => $labels];
        }
        return ['schema_version' => 'tackle-catalog/v1', 'data' => $data, 'fields' => Catalogue::fields()];
    }
}
