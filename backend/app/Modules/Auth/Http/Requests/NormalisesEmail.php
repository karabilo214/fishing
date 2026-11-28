<?php

declare(strict_types=1);

namespace App\Modules\Auth\Http\Requests;

trait NormalisesEmail
{
    protected function prepareForValidation(): void
    {
        $email = $this->input('email');

        if (is_string($email)) {
            $this->merge(['email' => mb_strtolower(trim($email))]);
        }
    }

    public function email(): string
    {
        return $this->string('email')->toString();
    }
}
