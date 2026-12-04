<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use Illuminate\Database\ConnectionInterface;
use stdClass;

/** Prepared transport cache, atomically replaced with its parent snapshot by explicit builds. */
final readonly class ReliefDelivery
{
    public const int MAX_PAGE_BYTES = 1024 * 1024;
    public const int MAX_FEATURES = 100;

    public function __construct(private ConnectionInterface $db) {}

    /** @param array<string,mixed> $snapshot */
    public function prepare(array $snapshot): void
    {
        $key = ['waterbody_id' => $snapshot['waterbody_id'], 'dataset_id' => $snapshot['dataset_id'], 'scope_key' => $snapshot['scope_key']];
        /** @var \Illuminate\Support\Collection<int,stdClass&object{feature_offset:int,revision:string,payload:string,payload_sha256:string}> $existing */
        $existing = $this->db->table('waterbody_relief_pages')->where($key)->orderBy('feature_offset')->get();
        if ($existing->isNotEmpty() && $existing->first()->feature_offset === -1
            && $existing->every(static fn($row): bool => $row->revision === $snapshot['revision'] && hash_equals($row->payload_sha256, hash('sha256', $row->payload)))) {
            // A missing page must also be repairable by the explicit operator action.
            /** @var array<string,mixed> $header */
            $header = json_decode($existing->first()->payload, true, flags: JSON_THROW_ON_ERROR);
            if (($header['prepared_pages'] ?? -1) === $existing->count() - 1) {
                return;
            }
        }
        /** @var array<string,mixed> $artifact */
        $artifact = $snapshot['artifact'];
        /** @var array{features:list<array<string,mixed>>} $collection */
        $collection = $artifact['feature_collection'];
        $features = $collection['features'];
        $manifest = array_intersect_key($artifact, array_flip(['schema_version', 'topology_version', 'status', 'source_sha256', 'data_date',
            'licence', 'attribution', 'quality', 'scale', 'vertical_reference', 'water_level_adjustment', 'zone_count', 'analysed_zone_count', 'excluded_zone_count']));
        $base = ['schema_version' => 'measured-relief-page/v1', ...$key, 'scope' => $snapshot['scope'], 'not_for_navigation' => true,
            'revision' => $snapshot['revision'], 'built_at' => $snapshot['built_at'], 'status' => 'current',
            'offset' => 0, 'next_offset' => null, 'total_features' => count($features), 'manifest' => $manifest, 'features' => []];
        $pages = [];
        $offset = 0;
        do {
            $page = [...$base, 'offset' => $offset, 'next_offset' => count($features)];
            foreach (array_slice($features, $offset, self::MAX_FEATURES) as $feature) {
                $candidate = $page;
                $candidate['features'][] = $feature;
                if (self::wireBytes($candidate) > self::MAX_PAGE_BYTES - 16) {
                    break;
                }
                $page = $candidate;
            }
            if ($page['features'] === [] && $offset < count($features)) {
                $base = [...$base, 'status' => 'delivery_too_large', 'manifest' => null, 'total_features' => null];
                $pages = [];
                break;
            }
            $next = $offset + count($page['features']);
            $page['next_offset'] = $next < count($features) ? $next : null;
            if (self::wireBytes($page) > self::MAX_PAGE_BYTES) {
                $base = [...$base, 'status' => 'delivery_too_large', 'manifest' => null, 'total_features' => null];
                $pages = [];
                break;
            }
            $pages[$offset] = $page;
            $offset = $next;
        } while ($offset < count($features));
        $this->db->table('waterbody_relief_pages')->where($key)->delete();
        $this->store($key, -1, [...$base, 'prepared_pages' => count($pages)]);
        foreach ($pages as $index => $page) {
            $this->store($key, $index, $page);
        }
    }

    /** @param array<string,mixed> $key
     * @param array<string,mixed> $page
     */
    private function store(array $key, int $offset, array $page): void
    {
        $payload = json_encode($page, JSON_THROW_ON_ERROR);
        $this->db->table('waterbody_relief_pages')->insert([...$key, 'feature_offset' => $offset,
            'revision' => $page['revision'], 'payload' => $payload, 'payload_sha256' => hash('sha256', $payload)]);
    }

    /** @param array<string,mixed> $page */
    public static function wireBytes(array $page): int
    {
        return strlen(json_encode(['data' => $page], JSON_THROW_ON_ERROR));
    }
}
