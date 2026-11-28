<?php

declare(strict_types=1);

namespace App\Modules\Admin\Infrastructure\Console;

use App\Modules\Admin\Domain\Models\AdminUser;
use App\Shared\Contracts\Audit\AuditTrail;
use Illuminate\Console\Command;

/**
 * Last resort when the only Super Admin lost the authenticator.
 */
final class ResetAdminTwoFactorCommand extends Command
{
    protected $signature = 'admin:reset-2fa {email}';

    protected $description = 'Force an admin to enrol a new authenticator at the next sign-in';

    public function handle(AuditTrail $audit): int
    {
        $admin = AdminUser::query()->where('email', mb_strtolower((string) $this->argument('email')))->first();

        if ($admin === null) {
            $this->error('Admin not found.');

            return self::FAILURE;
        }

        $admin->two_factor_secret = null;
        $admin->two_factor_confirmed_at = null;
        $admin->two_factor_last_timestep = null;
        $admin->save();
        $audit->record('admin.admin.two_factor_reset_from_console', 'admin', $admin->id);
        $this->info('Two-factor authentication reset.');

        return self::SUCCESS;
    }
}
