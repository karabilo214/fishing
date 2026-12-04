<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Http\Controllers;

use App\Modules\Waterbody\Application\ReliefPages;
use App\Modules\Waterbody\Http\Resources\ReliefPageResource;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Illuminate\Http\Request;
use Illuminate\Support\Str;
use InvalidArgumentException;

final readonly class ReliefPageController
{
    public function __construct(private ReliefPages $pages) {}

    public function __invoke(Request $request, string $waterbody, string $dataset): ReliefPageResource
    {
        $scope = $request->query('scope');
        $revision = $request->query('revision');
        $offset = $request->query('offset', '0');
        $limit = $request->query('limit', '100');
        if (!Str::isUuid($waterbody) || strlen($dataset) > 64
            || ($request->query->has('scope') && (!is_string($scope) || !preg_match('/^[a-f0-9]{64}$/D', $scope)))
            || ($request->query->has('revision') && (!is_string($revision) || !preg_match('/^[a-f0-9]{64}$/D', $revision)))
            || !is_string($offset) || !preg_match('/^(0|[1-9][0-9]{0,8})$/D', $offset)
            || !is_string($limit) || !preg_match('/^[1-9][0-9]{0,2}$/D', $limit)) {
            throw ApiException::of(ErrorCode::NotFound);
        }
        try {
            return new ReliefPageResource($this->pages->read($waterbody, $dataset, $scope, (int) $offset, $revision, (int) $limit));
        } catch (InvalidArgumentException) {
            throw ApiException::of(ErrorCode::NotFound);
        }
    }
}
