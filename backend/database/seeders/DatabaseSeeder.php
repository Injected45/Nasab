<?php

namespace Database\Seeders;

use App\Models\User;
use Illuminate\Database\Seeder;

class DatabaseSeeder extends Seeder
{
    /** Development data only. Production starts empty: use `php artisan nasab:create-admin`. */
    public function run(): void
    {
        $this->call(DevFamilySeeder::class);

        User::query()->create([
            'name' => 'مدير التطوير',
            'phone' => '+218910000000',
            'password' => 'password',
            'role' => 'super_admin',
            'linked_person_id' => 7,
        ]);
        User::query()->create([
            'name' => 'مشرف فرع سالم',
            'phone' => '+218910000001',
            'password' => 'password',
            'role' => 'branch_supervisor',
            'branch_root_person_id' => 4,
            'linked_person_id' => 6,
        ]);
        User::query()->create([
            'name' => 'عضو تجريبي',
            'phone' => '+218910000002',
            'password' => 'password',
            'role' => 'member',
            'linked_person_id' => 9,
        ]);
    }
}
