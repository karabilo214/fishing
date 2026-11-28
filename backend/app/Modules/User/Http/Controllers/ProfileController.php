<?php

declare(strict_types=1);

namespace App\Modules\User\Http\Controllers;

use App\Modules\User\Application\ProfileService;
use App\Modules\User\Http\Requests\UpdateProfileRequest;
use App\Modules\User\Http\Resources\ProfileResource;
use App\Shared\Security\ActorKey;
use Illuminate\Auth\AuthenticationException;
use Illuminate\Contracts\Auth\Authenticatable;
use Illuminate\Http\Request;

final readonly class ProfileController
{
    public function __construct(private ProfileService $profiles) {}

    /**
     * Own profile and display preferences.
     */
    public function show(Request $request): ProfileResource
    {
        return new ProfileResource($this->profiles->ensure($this->userId($request)));
    }

    /**
     * Update the profile partially. All fields are optional; null clears an optional field.
     */
    public function update(UpdateProfileRequest $request): ProfileResource
    {
        return new ProfileResource($this->profiles->update(
            $this->userId($request),
            $request->profileChanges(),
            $request->unitChanges(),
            $request->localeChange(),
        ));
    }

    private function userId(Request $request): string
    {
        $user = $request->user();

        if (! $user instanceof Authenticatable) {
            throw new AuthenticationException();
        }

        return ActorKey::identifier($user);
    }
}
