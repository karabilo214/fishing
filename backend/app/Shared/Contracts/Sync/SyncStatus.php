<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Sync;

enum SyncStatus: string
{
    /** The change is stored; the result carries the new server version. */
    case Applied = 'applied';

    /** The record changed on the server since baseVersion; nothing was overwritten. */
    case Conflict = 'conflict';

    /** The change is invalid (validation, unknown record); it will never be accepted as is. */
    case Rejected = 'rejected';
}
