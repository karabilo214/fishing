<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use InvalidArgumentException;

final class LocalizedWaterbodyNames
{
    /** @return array<string,string> */
    public static function read(mixed $value, mixed $legacyEnglish = null): array
    {
        if ($value === null) {
            $value = [];
        }
        if (!is_array($value) || array_diff(array_keys($value), ['en','de','ru','uk']) !== []) {
            throw new InvalidArgumentException('Supported source name languages required.');
        }
        if ($legacyEnglish !== null) {
            if (isset($value['en']) && $value['en'] !== $legacyEnglish) {
                throw new InvalidArgumentException('Conflicting source English names.');
            }
            $value['en'] = $legacyEnglish;
        }
        $names = [];
        foreach (['en','de','ru','uk'] as $language) {
            if (!array_key_exists($language, $value)) {
                continue;
            }
            $name = $value[$language];
            if (!is_string($name) || !mb_check_encoding($name, 'UTF-8') || trim($name) === '' || mb_strlen(trim($name)) > 255 || str_contains($name, "\0")) {
                throw new InvalidArgumentException('Valid source names required.');
            }
            $names[$language] = trim($name);
        }
        ksort($names);
        return $names;
    }
}
