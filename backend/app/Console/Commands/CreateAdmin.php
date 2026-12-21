<?php

namespace App\Console\Commands;

use App\Models\User;
use App\Support\Phone;
use Illuminate\Console\Command;

/** The first account of a new server. He signs in with his phone and a WhatsApp code. */
class CreateAdmin extends Command
{
    protected $signature = 'nasab:create-admin {name} {phone}';

    protected $description = 'Create a super_admin account (first production login, by WhatsApp code).';

    public function handle(): int
    {
        $phone = Phone::normalize($this->argument('phone'));
        if ($phone === null) {
            $this->error('Invalid phone number.');

            return self::FAILURE;
        }
        if (User::query()->where('phone', $phone)->exists()) {
            $this->error('A user with this phone already exists.');

            return self::FAILURE;
        }

        User::query()->create(['name' => $this->argument('name'), 'phone' => $phone, 'role' => 'super_admin']);
        $this->info("Super admin created ($phone). He signs in with this phone and a WhatsApp code.");

        return self::SUCCESS;
    }
}
