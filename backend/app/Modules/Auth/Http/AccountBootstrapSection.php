<?php

declare(strict_types=1);

namespace App\Modules\Auth\Http;

use App\Modules\Auth\Domain\Models\User;
use App\Modules\Auth\Http\Resources\AccountResource;
use App\Shared\Contracts\Bootstrap\BootstrapSection;
use Illuminate\Http\Request;

final readonly class AccountBootstrapSection implements BootstrapSection
{
    public function __construct(private Request $request) {}

    public function key(): string
    {
        return 'account';
    }

    public function data(string $userId): array
    {
        /** @var array<string, mixed> $data */
        $data = (new AccountResource(User::query()->findOrFail($userId)))->resolve($this->request);

        return $data;
    }
}
