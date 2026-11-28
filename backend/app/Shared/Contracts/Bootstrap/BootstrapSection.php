<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Bootstrap;

/**
 * A section of GET /api/v1/bootstrap: everything the app needs right after start, in one request (spec §5).
 * Modules register implementations with the container tag BootstrapSection::TAG.
 */
interface BootstrapSection
{
    public const string TAG = 'bootstrap.sections';

    /**
     * Top-level key in the response, e.g. "profile".
     */
    public function key(): string;

    /**
     * @return array<string, mixed>
     */
    public function data(string $userId): array;
}
