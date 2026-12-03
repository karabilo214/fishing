<?php

declare(strict_types=1);

namespace App\Modules\FishingSessions\Application;

use App\Shared\Contracts\Media\MediaReferenceSource;
use Illuminate\Database\ConnectionInterface;

final readonly class FishingMediaReferences implements MediaReferenceSource
{
    public function __construct(private ConnectionInterface $db) {}

    public function referenced(string $owner, array $ids, ?string $excludingType = null, ?string $excludingId = null): array
    {
        $references = [];
        foreach (['fishing_event' => 'fishing_session_events', 'fishing_place_photo' => 'fishing_place_photos'] as $entity => $table) {
            $q = $this->db->table('fishing_media_links as links')->join($table . ' as record', 'record.id', '=', 'links.record_id')
                ->join('fishing_sessions as parent', 'parent.id', '=', 'record.session_id')
                ->where('links.entity', $entity)->where('links.user_id', $owner)->where('record.user_id', $owner)
                ->where('parent.user_id', $owner)->where('record.deleted', false)->where('parent.deleted', false)->whereIn('links.media_id', $ids);
            if ($excludingType === $entity && $excludingId !== null) {
                $q->where('record.id', '!=', $excludingId);
            }
            /** @var list<string> $found */
            $found = $q->distinct()->pluck('links.media_id')->all();
            array_push($references, ...$found);
        }
        return array_values(array_unique($references));
    }
}
