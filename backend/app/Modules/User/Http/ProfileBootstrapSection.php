<?php

declare(strict_types=1);

namespace App\Modules\User\Http;

use App\Modules\User\Application\ProfileService;
use App\Modules\User\Http\Resources\ProfileResource;
use App\Shared\Contracts\Bootstrap\BootstrapSection;
use Illuminate\Http\Request;

final readonly class ProfileBootstrapSection implements BootstrapSection
{
    public function __construct(
        private ProfileService $profiles,
        private Request $request,
    ) {}

    public function key(): string
    {
        return 'profile';
    }

    public function data(string $userId): array
    {
        /** @var array<string, mixed> $data */
        $data = (new ProfileResource($this->profiles->ensure($userId)))->resolve($this->request);

        return $data;
    }
}
