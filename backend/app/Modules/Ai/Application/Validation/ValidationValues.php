<?php

declare(strict_types=1);

namespace App\Modules\Ai\Application\Validation;

use App\Shared\Contracts\Ai\AiRejectionReason;
use App\Shared\Contracts\Ai\AiResponseRejected;
use stdClass;

/** Typed access after JSON Schema validation; no coercion of model values. */
final class ValidationValues
{
    public static function text(mixed $value): string
    {
        return is_string($value) ? $value : throw new AiResponseRejected(AiRejectionReason::Structure);
    }

    /** @return list<stdClass> */
    public static function objects(mixed $value): array
    {
        if (! is_array($value) || ! array_is_list($value)) {
            throw new AiResponseRejected(AiRejectionReason::Structure);
        }
        $items = [];
        foreach ($value as $item) {
            if (! $item instanceof stdClass) {
                throw new AiResponseRejected(AiRejectionReason::Structure);
            }
            $items[] = $item;
        }
        return $items;
    }

    /** @return list<string> */
    public static function strings(mixed $value): array
    {
        if (! is_array($value) || ! array_is_list($value)) {
            throw new AiResponseRejected(AiRejectionReason::Structure);
        }
        return array_map(self::text(...), $value);
    }
}
