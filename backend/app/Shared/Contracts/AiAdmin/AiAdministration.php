<?php

declare(strict_types=1);

namespace App\Shared\Contracts\AiAdmin;

use App\Shared\Contracts\Ai\AiTaskType;
use DateTimeImmutable;

interface AiAdministration
{
    public function metadata(): AiAdminRecord;
    /** @return list<AiAdminRecord> */
    public function records(string $kind): array;
    public function instruction(AiTaskType $task, string $version): AiAdminRecord;
    /** @param array<string,mixed> $record */
    public function register(string $kind, array $record, string $reason): AiAdminRegistration;
    public function budget(): AiAdminRecord;
    /** @param array<string,mixed> $settings */
    public function configureBudget(int $baseVersion, array $settings, string $reason): AiAdminRecord;
    public function controlBudget(bool $stopped, int $baseControlVersion, string $reason): AiAdminRecord;
    public function usage(DateTimeImmutable $from, DateTimeImmutable $until): AiAdminRecord;
}
