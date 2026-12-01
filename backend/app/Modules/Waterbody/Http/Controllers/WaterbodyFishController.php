<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Controllers;

use App\Modules\Waterbody\Application\WaterbodyFish;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Illuminate\Http\JsonResponse;
use Illuminate\Support\Str;

final readonly class WaterbodyFishController
{
    public function __construct(private WaterbodyFish $fish) {}

    public function __invoke(string $waterbody): JsonResponse
    {
        $result = Str::isUuid($waterbody) ? $this->fish->forWaterbody($waterbody) : null;
        if ($result === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }

        return new JsonResponse(['data' => $result]);
    }
}
