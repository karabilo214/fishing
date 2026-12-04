<?php

declare(strict_types=1);

namespace App\Shared\Contracts\FishingHistory;

use App\Shared\Contracts\Recommendation\DailyFactsRequest;

interface PersonalHistory
{
    public const string INPUT_VERSION = 'ai-daily-history-input/v1';
    public const string DISCLOSURE_VERSION = 'ai-history-disclosure/v1';
    /** @param array<string,mixed> $facts
     * @param list<string> $tackleCategories
     * @return list<array{id:string,data:array<string,mixed>,source_ids:list<string>}>
     */
    public function select(DailyFactsRequest $request, array $facts, array $tackleCategories, ?HistoryContext $context = null): array;

    /** Recheck the exact projection after model latency, including late edits and deletion.
     * @param array<string,mixed> $data
     */
    public function matches(string $owner, string $id, ?string $waterbody, array $data): bool;
}
