<?php

declare(strict_types=1);

namespace App\Modules\Quota\Http\Controllers;

use App\Modules\Quota\Application\QuotaService;
use App\Modules\Quota\Http\Resources\QuotaBalanceResource;
use App\Shared\Security\ActorKey;
use Illuminate\Auth\AuthenticationException;
use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\AnonymousResourceCollection;

final readonly class QuotaController
{
    public function __construct(private QuotaService $quotas) {}

    /** Current quota periods belonging to the authenticated account. No defaults or tariff inference. */
    public function index(Request $request): AnonymousResourceCollection
    {
        $user = $request->user();
        if (! $user instanceof Authenticatable) {
            throw new AuthenticationException();
        }
        return QuotaBalanceResource::collection($this->quotas->balancesFor(ActorKey::identifier($user)));
    }
}
