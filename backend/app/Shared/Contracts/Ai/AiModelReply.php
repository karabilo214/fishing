<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

/** Untrusted model text, including when a provider reports completion. */
final readonly class AiModelReply
{
    public function __construct(public string $json, public AiModelReplyStatus $status = AiModelReplyStatus::Complete, public ?AiUsageReport $usage = null, public ?string $providerRequestId = null) {}
}
