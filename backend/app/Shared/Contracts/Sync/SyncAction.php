<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Sync;

enum SyncAction: string
{
    case Upsert = 'upsert';
    case Delete = 'delete';
}
