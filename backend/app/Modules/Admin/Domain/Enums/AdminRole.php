<?php

declare(strict_types=1);

namespace App\Modules\Admin\Domain\Enums;

/**
 * Admin roles from spec §28. The permission mapping is an initial proposal
 * (docs/ADMIN_PANEL.md) to be confirmed by the product owner; modules extend it
 * when they add admin screens (billing, moderation, data management).
 */
enum AdminRole: string
{
    case SuperAdmin = 'super_admin';
    case Support = 'support';
    case Moderator = 'moderator';
    case DataManager = 'data_manager';
    case Finance = 'finance';
    case TechnicalAdministrator = 'technical_administrator';

    /**
     * @return list<AdminPermission>
     */
    public function permissions(): array
    {
        return match ($this) {
            self::SuperAdmin => AdminPermission::cases(),
            self::Support => [AdminPermission::UsersView, AdminPermission::UsersBlock],
            self::Moderator => [AdminPermission::UsersView, AdminPermission::UsersBlock],
            self::DataManager => [AdminPermission::DataView, AdminPermission::ProvidersManage, AdminPermission::CataloguesView, AdminPermission::CataloguesManage],
            self::Finance => [AdminPermission::UsersView],
            self::TechnicalAdministrator => [
                AdminPermission::FeaturesManage, AdminPermission::AuditView, AdminPermission::DataView, AdminPermission::ProvidersManage,
            ],
        };
    }
}
