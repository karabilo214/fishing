<?php

declare(strict_types=1);

use App\Shared\Contracts\Quota\QuotaCharge;

it('rejects invalid resource keys, free charges and overflowing counters', function (string $resource, int $units): void {
    new QuotaCharge($resource, $units);
})->with([['',1],['client price',1],['valid',0],['valid',-1],['valid',2_147_483_648]])->throws(InvalidArgumentException::class);
