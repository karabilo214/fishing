<?php

declare(strict_types=1);

return [
    'code' => [
        'greeting' => 'Hallo!',
        'salutation' => 'Fishing Assistant',
        'verify_email' => [
            'subject' => 'Ihr Bestätigungscode: :code',
            'intro' => 'Geben Sie diesen Code in der App ein, um Ihre E-Mail-Adresse zu bestätigen:',
        ],
        'reset_password' => [
            'subject' => 'Code zum Zurücksetzen des Passworts: :code',
            'intro' => 'Geben Sie diesen Code in der App ein, um ein neues Passwort festzulegen:',
        ],
        'validity' => 'Der Code ist :minutes Minuten gültig.',
        'ignore' => 'Wenn Sie dies nicht angefordert haben, ignorieren Sie diese E-Mail einfach.',
    ],
];
