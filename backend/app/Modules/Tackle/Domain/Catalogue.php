<?php

declare(strict_types=1);

namespace App\Modules\Tackle\Domain;

final class Catalogue
{
    /** @return array<string,array{en:string,de:string,ru:string,uk:string}> */
    public static function categories(): array
    {
        return [
            'rods' => ['en' => 'Rods', 'de' => 'Ruten', 'ru' => 'Удилища', 'uk' => 'Вудилища'],
            'reels' => ['en' => 'Reels', 'de' => 'Rollen', 'ru' => 'Катушки', 'uk' => 'Котушки'],
            'lines' => ['en' => 'Lines', 'de' => 'Schnüre', 'ru' => 'Лески', 'uk' => 'Волосіні'],
            'lures' => ['en' => 'Lures', 'de' => 'Köder', 'ru' => 'Приманки', 'uk' => 'Принади'],
            'hooks' => ['en' => 'Hooks', 'de' => 'Haken', 'ru' => 'Крючки', 'uk' => 'Гачки'],
            'rigs' => ['en' => 'Rigs', 'de' => 'Montagen', 'ru' => 'Оснастки', 'uk' => 'Оснастки'],
            'other' => ['en' => 'Other', 'de' => 'Sonstiges', 'ru' => 'Другое', 'uk' => 'Інше'],
        ];
    }

    /** @return array{key:string,type:string,required:bool,unit:string} */
    public static function workingDepthField(): array
    {
        return ['key' => 'working_depth_m', 'type' => 'range', 'required' => false, 'unit' => 'm'];
    }

    /** @return list<array{key:string,type:string,required:bool,unit?:string}> */
    public static function fields(): array
    {
        $fields = [['key' => 'category', 'type' => 'category', 'required' => true], ['key' => 'name', 'type' => 'text', 'required' => true]];
        foreach (['type', 'color', 'size', 'material', 'manufacturer', 'model', 'notes'] as $key) {
            $fields[] = ['key' => $key, 'type' => 'text', 'required' => false];
        }
        $fields[] = ['key' => 'length_m', 'type' => 'number', 'required' => false, 'unit' => 'm'];
        $fields[] = self::workingDepthField();
        $fields[] = ['key' => 'weight_kg', 'type' => 'number', 'required' => false, 'unit' => 'kg'];
        $fields[] = ['key' => 'quantity', 'type' => 'integer', 'required' => false];
        $fields[] = ['key' => 'available', 'type' => 'boolean', 'required' => false];
        $fields[] = ['key' => 'archived', 'type' => 'boolean', 'required' => false];
        $fields[] = ['key' => 'photo_ids', 'type' => 'media_ids', 'required' => false];
        return $fields;
    }
}
