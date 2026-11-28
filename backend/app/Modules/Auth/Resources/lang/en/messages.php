<?php

declare(strict_types=1);

return [
    'code' => [
        'greeting' => 'Hello!',
        'salutation' => 'Fishing Assistant',
        'verify_email' => [
            'subject' => 'Your verification code: :code',
            'intro' => 'Enter this code in the app to confirm your email address:',
        ],
        'reset_password' => [
            'subject' => 'Password reset code: :code',
            'intro' => 'Enter this code in the app to set a new password:',
        ],
        'validity' => 'The code is valid for :minutes minutes.',
        'ignore' => 'If you did not request this, just ignore this email.',
    ],
];
