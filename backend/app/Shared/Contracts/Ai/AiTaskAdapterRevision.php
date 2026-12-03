<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

/** Distinct wire profiles retain independent replay-plan revisions. */
interface AiTaskAdapterRevision
{
    public function revisionFor(AiTaskConfiguration $configuration): string;
}
