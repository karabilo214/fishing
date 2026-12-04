<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Illuminate\Database\ConnectionInterface;
use InvalidArgumentException;
use JsonException;
use stdClass;
use UnexpectedValueException;

/** Reads a verified prepared page; never decodes the full artifact or computes topology. */
final readonly class ReliefPages
{
    public const int MAX_PAGE_BYTES = ReliefDelivery::MAX_PAGE_BYTES;
    public const int MAX_FEATURES = ReliefDelivery::MAX_FEATURES;

    public function __construct(private ConnectionInterface $db, private MeasuredReliefSource $sources) {}

    /** @return array<string,mixed> */
    public function read(string $waterbody, string $dataset, ?string $scope = null, int $offset = 0, ?string $revision = null, int $limit = self::MAX_FEATURES): array
    {
        if ($offset < 0 || $limit < 1 || $limit > self::MAX_FEATURES || ($offset > 0 && $revision === null)
            || ($revision !== null && !preg_match('/^[a-f0-9]{64}$/D', $revision))) {
            throw new InvalidArgumentException('Invalid relief page cursor.');
        }
        $waterbody = strtolower($waterbody);
        $key = ['waterbody_id' => $waterbody, 'dataset_id' => $dataset, 'scope_key' => $scope ?? 'waterbody'];
        $base = ['schema_version' => 'measured-relief-page/v1', ...$key, 'scope' => null, 'not_for_navigation' => true,
            'revision' => null, 'built_at' => null, 'offset' => $offset, 'next_offset' => null,
            'total_features' => null, 'manifest' => null, 'features' => []];
        try {
            return $this->db->transaction(function () use ($waterbody, $dataset, $scope, $offset, $revision, $limit, $key, $base): array {
                $source = $this->sources->lock($waterbody, $dataset, $scope);
                $snapshot = $this->db->table('waterbody_relief_snapshots')->where($key)->sharedLock()
                    ->first(['revision', 'input_fingerprint', 'built_at']);
                $base['scope'] = $source->metadata['scope'] ?? null;
                if ($snapshot === null) {
                    return [...$base, 'status' => 'not_built'];
                }
                /** @var stdClass&object{revision:string,input_fingerprint:string,built_at:string} $snapshot */
                $base = [...$base, 'revision' => $snapshot->revision, 'built_at' => $snapshot->built_at];
                if (!hash_equals($source->fingerprint, $snapshot->input_fingerprint)) {
                    return [...$base, 'status' => 'stale'];
                }
                if ($revision !== null && $revision !== $snapshot->revision) {
                    return [...$base, 'status' => 'revision_changed'];
                }
                $query = $this->db->table('waterbody_relief_pages')->where($key);
                $headerRow = (clone $query)->where('feature_offset', -1)->first();
                if ($headerRow === null) {
                    return [...$base, 'status' => 'not_built'];
                }
                $header = $this->decode($headerRow, $key, $snapshot->revision);
                if ($header['status'] !== 'current') {
                    return [...$base, 'status' => $header['status']];
                }
                $total = $header['total_features'];
                if (!is_int($total) || $total < 0 || $header['scope'] !== $base['scope']) {
                    throw new UnexpectedValueException('Invalid relief page manifest.');
                }
                if ($offset > $total) {
                    throw ApiException::of(ErrorCode::NotFound);
                }
                if ($offset === $total) {
                    return [...$base, 'status' => 'current', 'total_features' => $total, 'manifest' => $header['manifest']];
                }
                $row = (clone $query)->where('feature_offset', '>=', 0)->where('feature_offset', '<=', $offset)->orderByDesc('feature_offset')->first();
                if ($row === null) {
                    throw new UnexpectedValueException('Missing prepared relief page.');
                }
                $page = $this->decode($row, $key, $snapshot->revision);
                /** @var list<array<string,mixed>> $features */
                $features = $page['features'];
                /** @var int $start */
                $start = $page['offset'];
                if ($page['manifest'] !== $header['manifest'] || $page['scope'] !== $base['scope']
                    || $start > $offset || $start + count($features) <= $offset) {
                    throw new UnexpectedValueException('Invalid prepared relief page bounds.');
                }
                $features = array_slice($features, $offset - $start, $limit);
                $next = $offset + count($features);
                $result = [...$base, 'status' => 'current', 'manifest' => $header['manifest'], 'total_features' => $total,
                    'features' => $features, 'next_offset' => $next < $total ? $next : null];
                if ($next > $total || ReliefDelivery::wireBytes($result) > self::MAX_PAGE_BYTES) {
                    throw new UnexpectedValueException('Invalid prepared relief page size.');
                }
                return $result;
            });
        } catch (ReliefSourceException $error) {
            if ($error->reason === 'not_found') {
                throw ApiException::of(ErrorCode::NotFound);
            }
            return [...$base, 'status' => $error->reason];
        } catch (UnexpectedValueException|JsonException) {
            return [...$base, 'status' => 'unavailable'];
        }
    }

    /** @param array<string,string> $key
     * @return array<string,mixed>
     */
    private function decode(stdClass $row, array $key, string $revision): array
    {
        /** @var stdClass&object{revision:string,payload:string,payload_sha256:string} $row */
        if ($row->revision !== $revision || !hash_equals($row->payload_sha256, hash('sha256', $row->payload))
            || strlen($row->payload) > self::MAX_PAGE_BYTES) {
            throw new UnexpectedValueException('Prepared relief page integrity failed.');
        }
        /** @var array<string,mixed> $page */
        $page = json_decode($row->payload, true, flags: JSON_THROW_ON_ERROR);
        foreach ($key as $field => $value) {
            if (($page[$field] ?? null) !== $value) {
                throw new UnexpectedValueException('Prepared relief page scope failed.');
            }
        }
        if (($page['revision'] ?? null) !== $revision) {
            throw new UnexpectedValueException('Prepared relief page revision failed.');
        }
        return $page;
    }
}
