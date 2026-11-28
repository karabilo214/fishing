<?php

declare(strict_types=1);

return [
    'code' => [
        'greeting' => 'Hallo!',
        'salutation' => 'FishTactix',
        'verify_email' => [
            'subject' => 'Ihr Bestätigungscode: :code',
            'intro' => 'Geben Sie diesen Code in der App ein, um Ihre E-Mail-Adresse zu bestätigen:',
        ],
        'reset_password' => [
            'subject' => 'Code zum Zurücksetzen des Passworts: :code',
            'intro' => 'Geben Sie diesen Code in der App ein, um ein neues Passwort festzulegen:',
        ],
        'delete_account' => [
            'subject' => 'Code zum Löschen Ihres Kontos: :code',
            'intro' => 'Geben Sie diesen Code in der App ein, um das Löschen Ihres Kontos zu bestätigen:',
        ],
        'validity' => 'Der Code ist :minutes Minuten gültig.',
        'ignore' => 'Wenn Sie dies nicht angefordert haben, ignorieren Sie diese E-Mail einfach.',
    ],
    'deletion' => [
        'scheduled' => [
            'subject' => 'Ihr Konto wird gelöscht',
            'body' => 'Ihr Konto wird am :date gelöscht. Bis dahin können Sie das Löschen abbrechen: Melden Sie sich einfach wieder in der App an.',
        ],
        'cancelled' => [
            'subject' => 'Kontolöschung abgebrochen',
            'body' => 'Sie haben sich angemeldet, daher wurde das Löschen Ihres Kontos abgebrochen. Wenn Sie das nicht waren, ändern Sie Ihr Passwort.',
        ],
        'completed' => [
            'subject' => 'Ihr Konto wurde gelöscht',
            'body' => 'Ihr Konto und alle zugehörigen Daten wurden gelöscht. Danke, dass Sie mit uns geangelt haben.',
        ],
    ],
];
