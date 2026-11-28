<?php

declare(strict_types=1);

return [
    'code' => [
        'greeting' => 'Здравствуйте!',
        'salutation' => 'Fishing Assistant',
        'verify_email' => [
            'subject' => 'Код подтверждения: :code',
            'intro' => 'Введите этот код в приложении, чтобы подтвердить адрес электронной почты:',
        ],
        'reset_password' => [
            'subject' => 'Код для сброса пароля: :code',
            'intro' => 'Введите этот код в приложении, чтобы задать новый пароль:',
        ],
        'validity' => 'Код действует :minutes минут.',
        'ignore' => 'Если вы этого не запрашивали, просто проигнорируйте письмо.',
    ],
];
