<?php

declare(strict_types=1);

namespace App\Shared\Contracts\AiAdmin;

final readonly class AiAdminRegistration
{
    public function __construct(public AiAdminRecord $record, public bool $created) {}
}
