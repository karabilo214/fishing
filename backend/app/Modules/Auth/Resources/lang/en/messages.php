<?php

declare(strict_types=1);

return [
    'code' => [
        'greeting' => 'Hello!',
        'salutation' => 'FishTactix',
        'verify_email' => [
            'subject' => 'Your verification code: :code',
            'intro' => 'Enter this code in the app to confirm your email address:',
        ],
        'reset_password' => [
            'subject' => 'Password reset code: :code',
            'intro' => 'Enter this code in the app to set a new password:',
        ],
        'delete_account' => [
            'subject' => 'Code to delete your account: :code',
            'intro' => 'Enter this code in the app to confirm deleting your account:',
        ],
        'validity' => 'The code is valid for :minutes minutes.',
        'ignore' => 'If you did not request this, just ignore this email.',
    ],
    'deletion' => [
        'scheduled' => [
            'subject' => 'Your account will be deleted',
            'body' => 'Your account is scheduled for deletion on :date. Until then you can cancel it: just sign in to the app again.',
        ],
        'cancelled' => [
            'subject' => 'Account deletion cancelled',
            'body' => 'You signed in, so the deletion of your account has been cancelled. If this was not you, change your password.',
        ],
        'completed' => [
            'subject' => 'Your account has been deleted',
            'body' => 'Your account and all its data have been deleted. Thank you for fishing with us.',
        ],
    ],
];
