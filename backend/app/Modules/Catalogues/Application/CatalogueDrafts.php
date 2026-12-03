<?php

declare(strict_types=1);

namespace App\Modules\Catalogues\Application;

use App\Modules\Catalogues\Domain\EditorialPayloads;
use App\Shared\Contracts\Audit\AuditTrail;
use App\Shared\Contracts\Species\SpeciesCatalogue;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Illuminate\Database\ConnectionInterface;
use Illuminate\Support\Str;
use stdClass;

final readonly class CatalogueDrafts
{
    public function __construct(private ConnectionInterface $db, private AuditTrail $audit, private SpeciesCatalogue $species) {}
    /** @param array<string,mixed> $payload
     * @return array<string,mixed> */
    public function create(string $kind, ?string $scope, ?string $source, ?string $base, array $payload, string $reason): array
    {
        EditorialPayloads::validate($kind, $payload);
        self::reason($reason);
        if ($kind === 'species') {
            if ($scope === null || $source === null || $this->species->sourceFind($scope, $source) === null) {
                throw ApiException::of(ErrorCode::NotFound);
            }
            $this->species->sourceMetadata($source);
        } elseif ($kind === 'measurement_model') {
            $scope ??= (string) Str::uuid();
            $source ??= PublishedCatalogueReader::string($this->species->sourceMetadata()['version']);
        } elseif ($kind === 'tackle_categories') {
            $scope = null;
            $source = null;
        } else {
            EditorialPayloads::bad();
        }
        $id = (string) Str::uuid();
        return $this->db->transaction(function () use ($id, $kind, $scope, $source, $base, $payload, $reason): array {
            $this->db->table('catalogue_drafts')->insert(['id' => $id,'kind' => $kind,'scope_id' => $scope,'source_version' => $source,'base_active_version' => $base,'payload' => json_encode($payload, JSON_THROW_ON_ERROR),'created_at' => now('UTC'),'updated_at' => now('UTC')]);
            $this->audit->record('admin.catalogue.draft_created', 'catalogue_draft', $id, ['channel' => 'admin','kind' => $kind,'reason' => $reason]);
            return $this->get($id);
        });
    }
    /** @param array<string,mixed> $payload
     * @return array<string,mixed> */
    public function update(string $id, int $base, array $payload, string $reason): array
    {
        self::reason($reason);
        return $this->db->transaction(function () use ($id, $base, $payload, $reason): array {
            $row = $this->db->table('catalogue_drafts')->where('id', $id)->lockForUpdate()->first();
            if ($row === null) {
                throw ApiException::of(ErrorCode::NotFound);
            }
            if ($row->status !== 'draft' || $row->version !== $base) {
                throw ApiException::of(ErrorCode::Conflict);
            }
            EditorialPayloads::validate(PublishedCatalogueReader::string($row->kind), $payload);
            $this->db->table('catalogue_drafts')->where('id', $id)->update(['payload' => json_encode($payload, JSON_THROW_ON_ERROR),'version' => $base + 1,'updated_at' => now('UTC')]);
            $this->audit->record('admin.catalogue.draft_updated', 'catalogue_draft', $id, ['channel' => 'admin','base_version' => $base,'reason' => $reason]);
            return $this->get($id);
        });
    }
    /**
     * @return array<string,mixed> */
    public function get(string $id): array
    {
        $row = $this->db->table('catalogue_drafts')->where('id', $id)->first();
        if ($row === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }return self::data($row);
    }
    /**
     * @return array<string,mixed> */
    public static function data(stdClass $row): array
    {
        /** @var stdClass&object{id:string,kind:string,scope_id:?string,version:int,status:string,source_version:?string,base_active_version:?string,payload:string,published_version:?string,created_at:string,updated_at:string} $row */
        return ['id' => $row->id,'kind' => $row->kind,'scope_id' => $row->scope_id,'version' => $row->version,'status' => $row->status,'source_version' => $row->source_version,'base_active_version' => $row->base_active_version,'payload' => PublishedCatalogueReader::decode($row->payload),'published_version' => $row->published_version,'created_at' => PublishedCatalogueReader::date($row->created_at),'updated_at' => PublishedCatalogueReader::date($row->updated_at)];
    }
    public static function reason(string $reason): void
    {
        if (mb_strlen(trim($reason)) < 3 || mb_strlen($reason) > 500) {
            EditorialPayloads::bad();
        }
    }
}
