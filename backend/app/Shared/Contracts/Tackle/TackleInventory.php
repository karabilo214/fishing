<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Tackle;

use App\Shared\Contracts\Recommendation\FactSection;

/** One immutable inventory read supplies both references and their factual evidence. */
final readonly class TackleInventory
{
    /** @param list<array<string,mixed>> $items */
    public function __construct(public array $items) {}

    /** @return list<array{id:mixed,data:object,source_ids:list<string>}> */
    public function contextRecords(): array
    {
        return array_map(static function (array $item): array {
            $id = $item['id'];
            unset($item['id']);
            return ['id' => $id, 'data' => (object) $item, 'source_ids' => ['user_supplied_tackle']];
        }, $this->items);
    }

    public function facts(): FactSection
    {
        $items = array_map(static function (array $item): array {
            unset($item['id']);
            return $item;
        }, $this->items);
        return FactSection::known(['available_items_count' => count($items), 'items' => $items], [['id' => 'user_supplied_tackle']]);
    }
}
