<?php

declare(strict_types=1);

namespace App\Modules\Tackle\Application;

use App\Shared\Contracts\Media\MediaReferenceSource;
use Illuminate\Database\ConnectionInterface;

final readonly class TackleMediaReferences implements MediaReferenceSource
{
    public function __construct(private ConnectionInterface $db) {}

    public function referenced(string $owner, array $ids, ?string $excludingType = null, ?string $excludingId = null): array
    {
        $query = $this->db->table('tackle_photos')->join('user_tackle', 'user_tackle.id', '=', 'tackle_photos.tackle_id')
            ->where('user_tackle.user_id', $owner)->where('user_tackle.deleted', false)->whereIn('media_id', $ids);
        if ($excludingType === 'tackle' && $excludingId !== null) {
            $query->where('tackle_id', '!=', $excludingId);
        }
        /** @var list<string> $references */
        $references = $query->distinct()->pluck('media_id')->all();
        return $references;
    }
}
