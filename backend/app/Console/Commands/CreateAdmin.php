<?php

namespace App\Console\Commands;

use App\Models\User;
use Illuminate\Console\Command;

class CreateAdmin extends Command
{
    protected $signature = 'nasab:create-admin {name} {phone} {--password= : Omit to be prompted}';

    protected $description = 'Create a super_admin account (first production login).';

    public function handle(): int
    {
        $password = $this->option('password') ?: $this->secret('Password (min 8 chars)');
        if (strlen((string) $password) < 8) {
            $this->error('Password must be at least 8 characters.');

            return self::FAILURE;
        }
        if (User::query()->where('phone', $this->argument('phone'))->exists()) {
            $this->error('A user with this phone already exists.');

            return self::FAILURE;
        }

        User::query()->create([
            'name' => $this->argument('name'),
            'phone' => $this->argument('phone'),
            'password' => $password,
            'role' => 'super_admin',
        ]);
        $this->info('Super admin created.');

        return self::SUCCESS;
    }
}
