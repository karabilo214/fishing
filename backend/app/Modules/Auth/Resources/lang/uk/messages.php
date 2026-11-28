<?php

declare(strict_types=1);

return [
    'code' => [
        'greeting' => 'Вітаємо!',
        'salutation' => 'Fishing Assistant',
        'verify_email' => [
            'subject' => 'Код підтвердження: :code',
            'intro' => 'Введіть цей код у застосунку, щоб підтвердити адресу електронної пошти:',
        ],
        'reset_password' => [
            'subject' => 'Код для скидання пароля: :code',
            'intro' => 'Введіть цей код у застосунку, щоб встановити новий пароль:',
        ],
        'validity' => 'Код дійсний :minutes хвилин.',
        'ignore' => 'Якщо ви цього не запитували, просто проігноруйте лист.',
    ],
];
