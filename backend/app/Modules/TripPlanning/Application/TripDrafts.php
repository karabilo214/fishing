<?php

declare(strict_types=1);

namespace App\Modules\TripPlanning\Application;

use App\Modules\TripPlanning\Domain\TripDraftRecord;
use Carbon\CarbonImmutable;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Support\Str;
use stdClass;
use Symfony\Component\HttpKernel\Exception\NotFoundHttpException;

/** Account-owned inputs only; saving a plan never calls weather, routing or AI. */
final readonly class TripDrafts
{
    public function __construct(private ConnectionInterface $db) {}

    /** @return list<TripDraftRecord> */
    public function list(string $owner): array
    {
        return array_values($this->db->table('trip_drafts')->where('user_id', $owner)->where('deleted', false)->orderByDesc('updated_at')->get()->map(fn(stdClass $row): TripDraftRecord => self::record($row))->all());
    }

    public function get(string $owner, string $id): TripDraftRecord
    {
        $row = $this->db->table('trip_drafts')->where('user_id', $owner)->where('id', $id)->where('deleted', false)->first() ?? throw new NotFoundHttpException();

        return self::record($row);
    }

    /** @param array<string,mixed> $input */
    public function create(string $owner, array $input): TripDraftRecord
    {
        $id = (string) Str::uuid();
        $this->db->table('trip_drafts')->insert(['id' => $id, 'user_id' => $owner, 'input' => json_encode((object) $input, JSON_THROW_ON_ERROR), 'created_at' => now(), 'updated_at' => now()]);

        return $this->get($owner, $id);
    }

    /** @param array<string,mixed> $input */
    public function update(string $owner, string $id, array $input): TripDraftRecord
    {
        $this->get($owner, $id);
        $this->db->table('trip_drafts')->where('user_id', $owner)->where('id', $id)->update(['input' => json_encode((object) $input, JSON_THROW_ON_ERROR), 'updated_at' => now()]);

        return $this->get($owner, $id);
    }

    public function delete(string $owner, string $id): void
    {
        $this->get($owner, $id);
        $this->db->table('trip_drafts')->where('user_id', $owner)->where('id', $id)->update(['deleted' => true, 'updated_at' => now()]);
    }
    private static function record(stdClass $row): TripDraftRecord
    {
        /** @var stdClass&object{id:string,version:int,input:string,created_at:string,updated_at:string} $row */
        /** @var array<string,mixed> $input */
        $input = json_decode($row->input, true, flags: JSON_THROW_ON_ERROR);

        return new TripDraftRecord(
            $row->id,
            $row->version,
            $input,
            CarbonImmutable::parse($row->created_at)->utc()->format('Y-m-d\TH:i:s.u\Z'),
            CarbonImmutable::parse($row->updated_at)->utc()->format('Y-m-d\TH:i:s.u\Z'),
        );
    }
}
