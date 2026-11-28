<?php

declare(strict_types=1);

namespace App\Modules\Auth\Http\Requests;

use App\Modules\Auth\Contracts\Accounts;

trait LocaleRules
{
    /**
     * @return array<string, list<string>>
     */
    protected function localeRules(): array
    {
        return ['locale' => ['nullable', 'string', 'in:' . implode(',', Accounts::LOCALES)]];
    }

    public function locale(): string
    {
        return $this->filled('locale') ? $this->string('locale')->toString() : 'en';
    }
}
