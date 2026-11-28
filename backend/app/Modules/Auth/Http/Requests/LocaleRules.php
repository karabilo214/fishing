<?php

declare(strict_types=1);

namespace App\Modules\Auth\Http\Requests;

trait LocaleRules
{
    /** Interface languages of V1 (spec §30). */
    public const array LOCALES = ['en', 'de', 'ru', 'uk'];

    /**
     * @return array<string, list<string>>
     */
    protected function localeRules(): array
    {
        return ['locale' => ['nullable', 'string', 'in:' . implode(',', self::LOCALES)]];
    }

    public function locale(): string
    {
        return $this->filled('locale') ? $this->string('locale')->toString() : 'en';
    }
}
