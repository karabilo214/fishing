<?php

declare(strict_types=1);

namespace App\Modules\Tackle\Application\Facts;

use App\Shared\Contracts\Providers\GeoPoint;
use App\Shared\Contracts\Recommendation\DailyFactSource;
use App\Shared\Contracts\Recommendation\DailyFactsRequest;
use App\Shared\Contracts\Recommendation\FactSection;
use App\Shared\Contracts\Tackle\OwnedTackle;

final readonly class TackleFacts implements DailyFactSource
{
    public function __construct(private OwnedTackle $tackle) {}
    public function collect(DailyFactsRequest $request, GeoPoint $location): array
    {
        if ($request->userId === null) {
            return ['tackle' => FactSection::missing('guest')];
        }
        return ['tackle' => $this->tackle->snapshot($request->userId)->facts()];
    }
}
