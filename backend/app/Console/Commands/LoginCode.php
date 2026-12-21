<?php

namespace App\Console\Commands;

use App\Models\User;
use App\Services\LoginCodes;
use App\Support\Phone;
use Illuminate\Console\Command;

/**
 * A sign-in code printed here instead of sent by WhatsApp: for when the
 * gateway is down, or an account's number cannot receive messages. Run it as
 * the user that runs PHP, so both use the same cache.
 */
class LoginCode extends Command
{
    protected $signature = 'nasab:login-code {phone}';

    protected $description = 'Print a sign-in code valid for 10 minutes (no WhatsApp message).';

    public function handle(LoginCodes $codes): int
    {
        $user = User::query()->where('phone', Phone::normalize($this->argument('phone')) ?? '')->first();
        if ($user === null || ! $user->is_active) {
            $this->error('No active account with this phone.');

            return self::FAILURE;
        }
        $codes->unlock($user);
        $this->info('Sign-in code for '.$user->name.': '.$codes->create($user, 600));

        return self::SUCCESS;
    }
}
