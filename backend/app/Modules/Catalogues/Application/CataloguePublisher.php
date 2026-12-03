<?php

declare(strict_types=1);

namespace App\Modules\Catalogues\Application;

use App\Modules\Catalogues\Domain\CatalogueJson;
use App\Modules\Catalogues\Domain\EditorialPayloads;
use App\Shared\Contracts\Audit\AuditTrail;
use App\Shared\Contracts\Species\SpeciesCatalogue;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Illuminate\Database\ConnectionInterface;
use PDO;

final readonly class CataloguePublisher
{
    public function __construct(private ConnectionInterface $db, private SpeciesCatalogue $species, private PublishedCatalogueReader $published, private AuditTrail $audit) {}
    /**
     * @return array<string,mixed> */
    public function publish(string $id, int $base, ?string $expected, string $reason): array
    {
        CatalogueDrafts::reason($reason);
        return $this->db->transaction(function () use ($id, $base, $expected, $reason): array {
            $draft = $this->db->table('catalogue_drafts')->where('id', $id)->lockForUpdate()->first();
            if ($draft === null) {
                throw ApiException::of(ErrorCode::NotFound);
            }
            if ($draft->version !== $base) {
                throw ApiException::of(ErrorCode::Conflict);
            }
            if ($draft->status === 'published') {
                return CatalogueDrafts::data($draft);
            }
            $kind = PublishedCatalogueReader::string($draft->kind);
            $scope = $draft->scope_id;
            $key = $kind === 'measurement_model' ? 'measurement_model:' . PublishedCatalogueReader::string($scope) : $kind;
            $this->db->table('catalogue_heads')->insertOrIgnore(['key' => $key]);
            $head = $this->db->table('catalogue_heads')->where('key', $key)->lockForUpdate()->first();
            if ($head === null || $head->version !== $expected || $draft->base_active_version !== $expected) {
                throw ApiException::of(ErrorCode::Conflict);
            }
            $payload = PublishedCatalogueReader::decode(PublishedCatalogueReader::string($draft->payload));
            EditorialPayloads::validate($kind, $payload, true);
            $when = now('UTC')->format(DATE_ATOM);
            if ($kind === 'species') {
                $version = $this->publishSpecies($id, $scope, PublishedCatalogueReader::string($draft->source_version), $expected, $payload, $when);
            } else {
                if ($kind === 'measurement_model') {
                    if (!is_string($payload['species_id'] ?? null) || $this->species->find($payload['species_id'], PublishedCatalogueReader::string($draft->source_version)) === null) {
                        EditorialPayloads::bad();
                    }
                    $published = ['id' => $scope,'payload' => $payload,'normalized' => EditorialPayloads::normalize($payload),'automatic_use' => false];
                } else {
                    $categories = $payload['categories'];
                    if (!is_array($categories)) {
                        EditorialPayloads::bad();
                    }
                    /** @var list<array{id:string,labels:array<string,string>,position:int}> $categories */
                    usort($categories, static fn(array $a, array $b): int => $a['position'] <=> $b['position']);
                    $published = ['categories' => $categories];
                }
                $version = hash('sha256', CatalogueJson::encode(['draft_id' => $id,'payload' => $published,'published_at' => $when]));
                $this->db->table('catalogue_publications')->insert(['version' => $version,'kind' => $kind,'scope_id' => $scope,'source_version' => $draft->source_version,'payload' => json_encode($published, JSON_THROW_ON_ERROR),'published_at' => $when]);
            }
            $this->db->table('catalogue_publications')->where('version', $version)->where('sealed', false)->update(['sealed' => true]);
            $this->db->table('catalogue_heads')->where('key', $key)->update(['version' => $version]);
            $this->db->table('catalogue_drafts')->where('id', $id)->update(['status' => 'published','published_version' => $version,'updated_at' => $when]);
            $this->audit->record('admin.catalogue.published', 'catalogue_draft', $id, ['channel' => 'admin','kind' => $kind,'version' => $version,'base_active_version' => $expected,'reason' => $reason]);
            return CatalogueDrafts::data($this->db->table('catalogue_drafts')->where('id', $id)->firstOrFail());
        });
    }
    /** @param array<string,mixed> $payload */
    private function publishSpecies(string $draftId, mixed $scope, string $source, ?string $previous, array $payload, string $when): string
    {
        $sourceMeta = $this->species->sourceMetadata();
        if ($sourceMeta['version'] !== $source) {
            throw ApiException::of(ErrorCode::Conflict);
        }
        if ($previous !== null && $this->published->sourceVersion($previous) !== $source) {
            throw ApiException::of(ErrorCode::Conflict);
        }
        $path = sys_get_temp_dir() . '/fishtactix-editorial-' . bin2hex(random_bytes(16)) . '.sqlite';
        $file = @fopen($path, 'x+b');
        if ($file === false) {
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }fclose($file);
        if (!chmod($path, 0600)) {
            @unlink($path);
            throw ApiException::of(ErrorCode::ServiceUnavailable);
        }
        try {
            $stage = new PDO('sqlite:' . $path, null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
            $stage->exec('CREATE TABLE entries(id TEXT PRIMARY KEY,payload TEXT NOT NULL,editorial TEXT)');
            $insert = $stage->prepare('INSERT INTO entries VALUES (?,?,?)');
            if ($insert === false) {
                throw ApiException::of(ErrorCode::ServiceUnavailable);
            }
            $stage->beginTransaction();
            $digest = hash_init('sha256');
            $count = 0;
            $bytes = 0;
            $compressedBytes = 0;
            $gzip = deflate_init(ZLIB_ENCODING_GZIP, ['level' => 6]);
            if ($gzip === false) {
                throw ApiException::of(ErrorCode::ServiceUnavailable);
            }
            $after = null;
            do {
                $page = $this->species->sourcePage($source, $after);
                $ids = array_map(static fn(\App\Shared\Contracts\Species\TaxonMetadata $taxon): string => $taxon->id, $page);
                $old = [];
                if ($previous !== null && $ids !== []) {
                    foreach ($this->db->table('curated_species_overlays')->where('version', $previous)->whereIn('id', $ids)->get() as $row) {
                        $old[PublishedCatalogueReader::string($row->id)] = PublishedCatalogueReader::decode(PublishedCatalogueReader::string($row->payload));
                    }
                }
                foreach ($page as $taxon) {
                    $editorial = $taxon->id === $scope ? [...$payload,'provenance' => ['kind' => 'fishtactix_editorial','revision' => $draftId,'published_at' => $when]] : ($old[$taxon->id] ?? self::emptyEditorial());
                    $json = CatalogueJson::encode([...$taxon->data(),'editorial' => $editorial]);
                    $line = $json . "\n";
                    $count++;
                    $bytes += strlen($line);
                    hash_update($digest, $line);
                    $chunk = deflate_add($gzip, $line, ZLIB_NO_FLUSH);
                    if ($chunk === false) {
                        throw ApiException::of(ErrorCode::ServiceUnavailable);
                    }$compressedBytes += strlen($chunk);
                    $insert->execute([$taxon->id,$json,$editorial['provenance'] === null ? null : CatalogueJson::encode($editorial)]);
                    $after = $taxon->id;
                }
            } while (count($page) === 500);
            $tail = deflate_add($gzip, '', ZLIB_FINISH);
            if ($tail === false || $count !== $sourceMeta['count']) {
                throw ApiException::of(ErrorCode::ServiceUnavailable);
            }$compressedBytes += strlen($tail);
            $stage->commit();
            $version = hash_final($digest);
            $this->db->table('catalogue_publications')->insert(['version' => $version,'kind' => 'species','scope_id' => null,'source_version' => $source,'payload' => json_encode(['source_version' => $source,'count' => $count,'canonical_bytes' => $bytes,'canonical_gzip_bytes' => $compressedBytes,'sources' => $sourceMeta['sources']], JSON_THROW_ON_ERROR),'published_at' => $when]);
            $rows = $stage->query('SELECT id,payload,editorial FROM entries ORDER BY id');
            if ($rows === false) {
                throw ApiException::of(ErrorCode::ServiceUnavailable);
            }$batch = [];
            $overlays = [];
            while (($row = $rows->fetch(PDO::FETCH_ASSOC)) !== false) {
                $batch[] = ['version' => $version,'id' => $row['id'],'canonical_json' => $row['payload']];
                if ($row['editorial'] !== null) {
                    $overlays[] = ['version' => $version,'id' => $row['id'],'payload' => $row['editorial']];
                }if (count($batch) === 250) {
                    $this->db->table('curated_species_entries')->insert($batch);
                    if ($overlays !== []) {
                        $this->db->table('curated_species_overlays')->insert($overlays);
                    }$batch = [];
                    $overlays = [];
                }
            }
            if ($batch !== []) {
                $this->db->table('curated_species_entries')->insert($batch);
            }if ($overlays !== []) {
                $this->db->table('curated_species_overlays')->insert($overlays);
            }return $version;
        } finally {
            if (isset($stage) && $stage->inTransaction()) {
                $stage->rollBack();
            }
            unset($rows, $insert, $stage);
            @unlink($path);
        }
    }
    /**
     * @return array<string,mixed> */
    public static function emptyEditorial(): array
    {
        return ['names' => array_fill_keys(EditorialPayloads::LANGUAGES, null),'notes' => array_fill_keys(EditorialPayloads::LANGUAGES, null),'provenance' => null];
    }
}
