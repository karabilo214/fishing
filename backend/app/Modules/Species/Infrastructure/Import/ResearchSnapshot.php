<?php

declare(strict_types=1);

namespace App\Modules\Species\Infrastructure\Import;

use App\Modules\Species\Domain\CanonicalJson;
use App\Modules\Species\Domain\PreparedCatalogue;
use App\Modules\Species\Domain\TaxonomyProjection;
use PDO;
use Throwable;

final readonly class ResearchSnapshot
{
    public function __construct(private TaxonomyProjection $projection) {}
    public function prepare(string $sourcePath, string $sourcePin, string $reportPath, string $reportPin): PreparedCatalogue
    {
        $stagePath = null;
        try {
            $this->pin($sourcePath, $sourcePin);
            $this->pin($reportPath, $reportPin);
            $reportBytes = file_get_contents($reportPath, false, null, 0, 4 * 1024 * 1024 + 1);
            if ($reportBytes === false || strlen($reportBytes) > 4 * 1024 * 1024) {
                TaxonomyProjection::invalid();
            }
            $report = TaxonomyProjection::object(json_decode($reportBytes, true, 64, JSON_THROW_ON_ERROR));
            $source = new PDO('sqlite:' . realpath($sourcePath), null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,\Pdo\Sqlite::ATTR_OPEN_FLAGS => \Pdo\Sqlite::OPEN_READONLY]);
            $source->exec('PRAGMA query_only=ON');
            $source->exec('PRAGMA trusted_schema=OFF');
            $source->beginTransaction();
            $metadataStatement = $source->query("SELECT value FROM catalog_metadata WHERE key='merge_report'");
            if ($metadataStatement === false) {
                TaxonomyProjection::invalid();
            }
            $embeddedBytes = $metadataStatement->fetchColumn();
            if (!is_string($embeddedBytes)) {
                TaxonomyProjection::invalid();
            }
            $embedded = TaxonomyProjection::object(json_decode($embeddedBytes, true, 64, JSON_THROW_ON_ERROR));
            if (CanonicalJson::encode($embedded) !== CanonicalJson::encode($report) || ($report['schema'] ?? null) !== 'fishtactix.species-merge/v1'
                || ($report['matching_policy'] ?? null) !== 'exact_unique_scientific_name_in_one_accepted_col_release'
                || ($report['extinction_policy'] ?? null) !== 'exclude_any_explicit_true_keep_unknown_as_unknown' || ($report['index_rules_activated'] ?? null) !== false) {
                TaxonomyProjection::invalid();
            }
            $permission = TaxonomyProjection::object($report['permission'] ?? null);
            if (($permission['source'] ?? null) !== 'fishbase' || ($permission['status'] ?? null) !== 'confirmed_by_project_owner' || ($permission['reference'] ?? null) !== 'owner-confirmed:2026-11-29') {
                TaxonomyProjection::invalid();
            }
            $excluded = array_fill_keys(TaxonomyProjection::strings($report['excluded_extinct_source_ids'] ?? null), true);
            foreach (TaxonomyProjection::objects($report['unmatched_fishbase'] ?? null) as $unmatched) {
                $excluded[TaxonomyProjection::text($unmatched['taxon_id'] ?? null)] = true;
            }
            $stagePath = $this->createStagePath();
            $stage = new PDO('sqlite:' . $stagePath, null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
            $stage->exec('CREATE TABLE entries(id TEXT PRIMARY KEY, scientific_name TEXT UNIQUE NOT NULL, payload TEXT NOT NULL)');
            $insert = $stage->prepare('INSERT INTO entries VALUES (?,?,?)');
            $stage->beginTransaction();
            $rawDigest = hash_init('sha256');
            $count = 0;
            $sources = [];
            $conflicts = 0;
            $unknown = 0;
            $enriched = 0;
            $rows = $source->query('SELECT id,scientific_name,extinct,payload FROM species ORDER BY rowid');
            if ($rows === false) {
                TaxonomyProjection::invalid();
            }
            while (($row = $rows->fetch(PDO::FETCH_ASSOC)) !== false) {
                if (!is_string($row['payload'] ?? null) || strlen($row['payload']) > 1024 * 1024) {
                    TaxonomyProjection::invalid();
                }
                $raw = TaxonomyProjection::object(json_decode($row['payload'], true, 64, JSON_THROW_ON_ERROR));
                if (($raw['id'] ?? null) !== ($row['id'] ?? null) || ($raw['scientific_name'] ?? null) !== ($row['scientific_name'] ?? null)
                    || ($row['extinct'] !== null && $row['extinct'] !== 0) || ($raw['extinct'] ?? null) !== ($row['extinct'] === 0 ? false : null)) {
                    TaxonomyProjection::invalid();
                }
                hash_update($rawDigest, $row['payload']);
                $taxon = $this->projection->project($raw);
                $insert->execute([$taxon['id'],$taxon['scientific_name'],CanonicalJson::encode($taxon)]);
                foreach (TaxonomyProjection::objects($taxon['source_records']) as $record) {
                    /** @var array<string,?string> $record */
                    if (isset($excluded[TaxonomyProjection::text($record['id'] ?? null)])) {
                        TaxonomyProjection::invalid();
                    }
                    $header = TaxonomyProjection::header($record);
                    $key = TaxonomyProjection::text($header['id']);
                    if (isset($sources[$key]) && CanonicalJson::encode($sources[$key]) !== CanonicalJson::encode($header)) {
                        TaxonomyProjection::invalid();
                    }
                    $sources[$key] = $header;
                }
                $count++;
                $conflicts += (int) ($raw['conflicts'] !== []);
                $unknown += (int) ($raw['extinct'] === null);
                $enriched += (int) (TaxonomyProjection::objects($raw['biological_traits'] ?? null) !== []);
            }
            $source->commit();
            $stage->commit();
            $statistics = TaxonomyProjection::object($report['statistics'] ?? null);
            if ($count < 1 || ($statistics['species'] ?? null) !== $count || ($statistics['species_with_conflicts'] ?? null) !== $conflicts
                || ($statistics['extinction_unknown'] ?? null) !== $unknown || ($statistics['enriched_species'] ?? null) !== $enriched
                || !hash_equals(TaxonomyProjection::text($report['catalog_sha256'] ?? null), hash_final($rawDigest))) {
                TaxonomyProjection::invalid();
            }
            $digest = hash_init('sha256');
            $canonicalBytes = 0;
            $gzipBytes = 0;
            $gzip = deflate_init(ZLIB_ENCODING_GZIP, ['level' => 6]);
            if ($gzip === false) {
                TaxonomyProjection::invalid();
            }
            $normalized = $stage->query('SELECT payload FROM entries ORDER BY id');
            if ($normalized === false) {
                TaxonomyProjection::invalid();
            }
            while (($payload = $normalized->fetchColumn()) !== false) {
                $row = ['payload' => TaxonomyProjection::text($payload)];
                $line = $row['payload'] . "\n";
                hash_update($digest, $line);
                $canonicalBytes += strlen($line);
                $compressed = deflate_add($gzip, $line, ZLIB_NO_FLUSH);
                if ($compressed === false) {
                    TaxonomyProjection::invalid();
                }$gzipBytes += strlen($compressed);
            }
            $tail = deflate_add($gzip, '', ZLIB_FINISH);
            if ($tail === false) {
                TaxonomyProjection::invalid();
            }$gzipBytes += strlen($tail);
            $stage->exec('PRAGMA query_only=ON');
            $this->pin($sourcePath, $sourcePin);
            $this->pin($reportPath, $reportPin);
            ksort($sources, SORT_STRING);
            return new PreparedCatalogue($stage, $stagePath, hash_final($digest), $count, array_values($sources), $report, $sourcePin, $reportPin, $canonicalBytes, $gzipBytes);
        } catch (Throwable) {
            if (is_string($stagePath)) {
                @unlink($stagePath);
            }
            TaxonomyProjection::invalid();
        }
    }
    /** Public taxonomy staging only: cryptographic name and exclusive creation, never a private photo spool. */
    private function createStagePath(): string
    {
        $path = sys_get_temp_dir() . '/fishtactix-species-' . bin2hex(random_bytes(16)) . '.sqlite';
        $stream = @fopen($path, 'x+b');
        if ($stream === false) {
            TaxonomyProjection::invalid();
        }
        fclose($stream);
        if (!@chmod($path, 0600)) {
            @unlink($path);
            TaxonomyProjection::invalid();
        }
        return $path;
    }

    private function pin(string $path, string $pin): void
    {
        if (str_contains($path, '://') || !is_file($path) || !is_readable($path) || preg_match('/^[a-f0-9]{64}$/D', $pin) !== 1 || !hash_equals($pin, (string) hash_file('sha256', $path))) {
            TaxonomyProjection::invalid();
        }
    }
}
