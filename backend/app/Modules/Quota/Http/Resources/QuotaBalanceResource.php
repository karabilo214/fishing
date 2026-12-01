<?php

declare(strict_types=1);

namespace App\Modules\Quota\Http\Resources;

use App\Modules\Quota\Domain\QuotaBalance;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** @property QuotaBalance $resource */
final class QuotaBalanceResource extends JsonResource
{
    public function __construct(QuotaBalance $balance)
    {
        parent::__construct($balance);
    }

    /** @return array<string, mixed> */
    public function toArray(Request $request): array
    {
        $balance = $this->resource;
        return ['id' => $balance->id, 'resource' => $balance->resource, 'limit_units' => $balance->limitUnits,
            'reserved_units' => $balance->reservedUnits, 'consumed_units' => $balance->consumedUnits,
            'available_units' => $balance->availableUnits(), 'starts_at' => $balance->startsAt->format('Y-m-d\TH:i:s.uP'),
            'ends_at' => $balance->endsAt->format('Y-m-d\TH:i:s.uP')];
    }
}
