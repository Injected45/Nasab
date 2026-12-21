<?php

namespace Database\Seeders;

use App\Models\Setting;
use App\Models\User;
use App\Services\FamilyImporter;
use Illuminate\Database\Seeder;

class DatabaseSeeder extends Seeder
{
    /**
     * Loads the real family tree (database/data/prophet_family.json) plus
     * three development accounts. Production loads the same file with
     * `php artisan nasab:import-json database/data/prophet_family.json`
     * and creates its first account with `php artisan nasab:create-admin`.
     * (DevFamilySeeder is the 10-person demo used only by tests.)
     */
    public function run(): void
    {
        Setting::put('hide_sensitive_for_members', true);
        Setting::put('tree_version', 0);

        $file = database_path('data/prophet_family.json');
        app(FamilyImporter::class)->import(json_decode(file_get_contents($file), true, 512, JSON_THROW_ON_ERROR));

        // Development accounts only (password: "password").
        User::query()->create([
            'name' => 'مدير التطوير',
            'phone' => '+218910000000',
            'password' => 'password',
            'role' => 'super_admin',
            'linked_person_id' => 66,
        ]);
        User::query()->create([
            'name' => 'مشرف فرع برعاص',
            'phone' => '+218910000001',
            'password' => 'password',
            'role' => 'branch_supervisor',
            'branch_root_person_id' => 66,
            'linked_person_id' => 66,
        ]);
        // A subscriber as the owner described one (2026-12-21): المهدي عبدالله
        // محمد أبوفراج sees his line up to أبوفراج and his descendants, and
        // proposes additions in his own branch.
        User::query()->create([
            'name' => 'المهدي عبدالله محمد أبوفراج',
            'phone' => '+218910000002',
            'password' => 'password',
            'role' => 'member',
            'linked_person_id' => 219,
            'branch_root_person_id' => 219,
            'view_scope' => 'line',
            'view_root_person_id' => 152,
        ]);
    }
}
