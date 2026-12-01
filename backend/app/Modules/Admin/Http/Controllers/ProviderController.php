<?php

declare(strict_types=1);

namespace App\Modules\Admin\Http\Controllers;

use App\Shared\Contracts\Audit\AuditTrail;
use App\Shared\Contracts\DataAdmin\ProviderAdministration;
use App\Shared\Contracts\DataAdmin\ProviderStatus;
use App\Shared\Exceptions\ApiException;
use App\Shared\Exceptions\ErrorCode;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/**
 * External data providers in the admin panel (roadmap 2.5.1): terms and licence, coverage,
 * today's and the week's use, circuit state; a provider can be switched off and on, with a reason.
 */
final readonly class ProviderController
{
    public function __construct(private ProviderAdministration $providers, private AuditTrail $audit) {}

    public function index(): JsonResponse
    {
        return new JsonResponse(['data' => array_map(self::present(...), $this->providers->providers())]);
    }

    public function update(Request $request, string $provider): JsonResponse
    {
        $request->validate([
            'enabled' => ['required', 'boolean'],
            'reason' => ['required', 'string', 'min:3', 'max:500'],
        ]);
        $enabled = $request->boolean('enabled');
        $status = $this->providers->setEnabled($provider, $enabled);
        if ($status === null) {
            throw ApiException::of(ErrorCode::NotFound);
        }
        $this->audit->record($enabled ? 'admin.provider.enabled' : 'admin.provider.disabled', 'provider', $provider, [
            'reason' => $request->string('reason')->toString(),
        ]);

        return new JsonResponse(['data' => self::present($status)]);
    }

    /** @return array<string, mixed> */
    private static function present(ProviderStatus $p): array
    {
        return [
            'id' => $p->id,
            'kind' => $p->kind,
            'name' => $p->name,
            'licence' => $p->licence,
            'attribution' => $p->attribution,
            'commercial_use' => $p->commercialUse,
            'terms_url' => $p->termsUrl,
            'cost_model' => $p->costModel,
            'cost_note' => $p->costNote,
            'enabled' => $p->enabled,
            'priority' => $p->priority,
            'daily_quota' => $p->dailyQuota,
            'endpoint' => $p->endpoint,
            'coverage' => $p->coverage,
            'today' => $p->today,
            'week' => $p->week,
            'circuit_open' => $p->circuitOpen,
        ];
    }
}
