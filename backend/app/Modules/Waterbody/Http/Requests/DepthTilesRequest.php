<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Requests;

use App\Modules\Waterbody\Application\DepthTileKey;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\ValidationException;

final class DepthTilesRequest extends FormRequest
{
    /** @return array<string, list<string>> */
    public function rules(): array
    {
        return [
            'tiles' => ['required', 'array', 'list', 'min:1', 'max:12'],
            'tiles.*' => ['required', 'string', 'distinct', 'regex:/^(0|[1-9][0-9]{0,4})\.(0|[1-9][0-9]{0,4})$/D'],
        ];
    }

    /** @return list<DepthTileKey> */
    public function tiles(): array
    {
        if (array_keys($this->all()) !== ['tiles']) {
            throw ValidationException::withMessages(['tiles' => ['Only public tile keys are accepted.']]);
        }
        /** @var list<string> $raw */
        $raw = $this->validated('tiles');
        $tiles = [];
        foreach ($raw as $key) {
            $tile = DepthTileKey::parse($key);
            if ($tile === null) {
                throw ValidationException::withMessages(['tiles' => ['Invalid public tile key.']]);
            }
            $tiles[] = $tile;
        }

        return $tiles;
    }
}
