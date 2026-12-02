<?php

declare(strict_types=1);

namespace App\Modules\Media\Infrastructure\Console;

use App\Modules\Media\Application\MediaStore;
use Illuminate\Console\Command;

final class RecoverMedia extends Command
{
    protected $signature = 'media:recover {--abort-pending : Abort interrupted uploads and delete partial variants; run only after active upload requests are drained}';
    protected $description = 'Remove deleted or ownerless private variants before releasing their occupied quota';

    public function handle(MediaStore $store): int
    {
        return $store->cleanup(includePending: (bool) $this->option('abort-pending')) ? self::SUCCESS : self::FAILURE;
    }
}
