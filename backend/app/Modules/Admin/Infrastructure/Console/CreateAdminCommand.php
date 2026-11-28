<?php

declare(strict_types=1);

namespace App\Modules\Admin\Infrastructure\Console;

use App\Modules\Admin\Domain\Enums\AdminRole;
use App\Modules\Admin\Domain\Models\AdminUser;
use App\Shared\Contracts\Audit\AuditTrail;
use Illuminate\Console\Command;
use Illuminate\Support\Str;

/**
 * Creates the first Super Admin (or any admin) from the server console.
 */
final class CreateAdminCommand extends Command
{
    protected $signature = 'admin:create {email} {name} {--role=* : Role(s) to assign, default super_admin}';

    protected $description = 'Create an admin panel account with a generated one-time password';

    public function handle(AuditTrail $audit): int
    {
        $email = mb_strtolower((string) $this->argument('email'));

        if (AdminUser::query()->where('email', $email)->exists()) {
            $this->error("Admin {$email} already exists.");

            return self::FAILURE;
        }

        /** @var list<string> $roleNames */
        $roleNames = (array) $this->option('role') ?: [AdminRole::SuperAdmin->value];
        $roles = array_map(static fn(string $r): AdminRole => AdminRole::from($r), $roleNames);
        $password = Str::password(20, symbols: false);

        $admin = AdminUser::query()->create([
            'email' => $email,
            'name' => (string) $this->argument('name'),
            'password' => $password,
            'roles' => $roles,
        ]);
        $audit->record('admin.admin.created_from_console', 'admin', $admin->id, ['roles' => $roleNames]);

        $this->info("Admin {$email} created.");
        $this->line("One-time password: {$password}");
        $this->line('Sign in, enrol an authenticator app and change the password.');

        return self::SUCCESS;
    }
}
