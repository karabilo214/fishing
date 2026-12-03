<?php

declare(strict_types=1);

namespace App\Modules\Admin\Domain\Enums;

/**
 * Actions in the admin panel. Grows with each module that adds admin screens (spec §28).
 */
enum AdminPermission: string
{
    case CataloguesView = 'catalogues.view';
    case CataloguesManage = 'catalogues.manage';
    case UsersView = 'users.view';
    case UsersBlock = 'users.block';
    case FeaturesManage = 'features.manage';
    case AuditView = 'audit.view';
    case AdminsManage = 'admins.manage';
    case DataView = 'data.view';
    case ProvidersManage = 'providers.manage';
    case AiView = 'ai.view';
    case AiManage = 'ai.manage';
    case AiBudgetManage = 'ai.budget.manage';
    case AiUsageView = 'ai.usage.view';
}
