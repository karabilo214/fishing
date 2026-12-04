<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Controllers;

use App\Modules\Waterbody\Application\ReliefSnapshotQueries;
use App\Modules\Waterbody\Http\Resources\ReliefSnapshotResource;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Illuminate\Http\Request;
use Illuminate\Support\Str;

final readonly class ReliefSnapshotController
{
    public function __construct(private ReliefSnapshotQueries $queries) {}

    /** Reads an existing measured-source snapshot. Available to guests; never starts calculation. */
    public function __invoke(Request $request, string $waterbody, string $dataset): ReliefSnapshotResource
    {
        $scope = $request->query('scope');
        if ($request->query->has('scope') && (!is_string($scope) || !preg_match('/^[a-f0-9]{64}$/D', $scope))) {
            throw ApiException::of(ErrorCode::NotFound);
        }
        if (!Str::isUuid($waterbody) || strlen($dataset) > 64) {
            throw ApiException::of(ErrorCode::NotFound);
        }
        return new ReliefSnapshotResource($this->queries->read($waterbody, $dataset, $scope));
    }
}
