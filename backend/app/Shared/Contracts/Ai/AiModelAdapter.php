<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

/** Provider-specific HTTP/SDK transport. No quota changes or nested model retries. */
interface AiModelAdapter
{
    public const string TAG = 'ai.model_adapters';

    public function provider(): string;

    /** Stable wire wrapper/parser revision for request-plan audit. */
    public function revision(): string;

    /** Missing keys/disabled providers are skipped before any monetary reservation. */
    public function available(): bool;

    /** Enforce the supplied total HTTP timeout and map expected transport failures without payloads. */
    public function generate(AiModelCall $call): AiModelReply;
}
