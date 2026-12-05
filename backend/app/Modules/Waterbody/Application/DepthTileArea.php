<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

use App\Shared\Contracts\Providers\ImportedDatasetAccess;

final readonly class DepthTileArea
{
    public function __construct(
        private DepthGridQueries $grids,
        private DepthGridRequests $waterbodies,
        private DepthTileRequests $requests,
        private ImportedDatasetAccess $access,
    ) {}

    /**
     * @param list<DepthTileKey> $keys
     * @return array{tiles:list<array{key:string,status:string,modelled:bool,grid:?DepthGrid}>, fused:bool, model:bool}|null
     */
    public function get(string $waterbody, array $keys, string $actor): ?array
    {
        if (! $this->waterbodies->exists($waterbody)) {
            return null;
        }
        $fused = $this->access->allows('fused-nearshore-v1');
        $model = $this->access->allows('globathy-v1');
        $tiles = [];
        foreach ($keys as $tile) {
            if (! $this->grids->covers($waterbody, $tile)) {
                $tiles[] = ['key' => $tile->key, 'status' => 'outside_waterbody', 'modelled' => false, 'grid' => null];
                continue;
            }
            $scoped = $fused ? $this->grids->scoped($waterbody, $tile) : null;
            $ready = $scoped?->status === 'available';
            $grid = $ready ? $scoped : ($fused ? $this->grids->scoped($waterbody, $tile, legacy: true) : null);
            $status = $fused ? $this->requests->request($waterbody, $tile, $ready, $grid?->status === 'available', $actor) : 'provider_disabled';
            if ($grid?->status !== 'available' && $model) {
                $grid = $this->grids->model($waterbody, $tile);
            }
            $modelled = $grid->modelOnly ?? false;
            $display = $grid?->status === 'available' && (! $modelled || $model);
            $tiles[] = ['key' => $tile->key, 'status' => $status, 'modelled' => $display && $modelled, 'grid' => $display ? $grid : null];
        }

        return ['tiles' => $tiles, 'fused' => $fused, 'model' => $model];
    }
}
