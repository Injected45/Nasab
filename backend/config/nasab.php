<?php

return [
    // Sign-in by phone and password, beside the WhatsApp code. On for local
    // work and tests (the seeded accounts); in production only while it is
    // needed, set by NASAB_PASSWORD_LOGIN.
    'password_login' => (bool) env('NASAB_PASSWORD_LOGIN', in_array(env('APP_ENV'), ['local', 'testing'], true)),
];
