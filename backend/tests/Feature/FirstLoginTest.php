<?php

use App\Models\User;
use Illuminate\Support\Facades\DB;

/*
 * Owner, 2026-12-24: «إدارة المستخدمين» lists the activated accounts from the
 * oldest activation down. The accounts there before `first_login_at` get the
 * oldest trace of them in the app.
 */
it('gives the accounts there before it the oldest trace of them in the app', function () {
    $signedIn = User::factory()->member()->create(['last_login_at' => '2026-12-20 10:00:00']);
    $wrote = User::factory()->member()->create(['last_login_at' => '2026-12-22 10:00:00']);
    $session = User::factory()->member()->create(['last_login_at' => '2026-12-23 10:00:00']);
    $never = User::factory()->member()->create();
    DB::table('audit_logs')->insert([
        'user_id' => $wrote->id, 'action' => 'person.updated', 'subject_type' => 'person', 'created_at' => '2026-12-05 08:00:00',
    ]);
    $session->createToken('phone');
    DB::table('personal_access_tokens')->where('tokenable_id', $session->id)->update(['created_at' => '2026-12-10 09:30:00']);
    DB::table('users')->update(['first_login_at' => null]);

    (require database_path('migrations/2026_12_24_000200_add_first_login_to_users.php'))->fill();

    $first = fn (User $u) => DB::table('users')->where('id', $u->id)->value('first_login_at');
    expect($first($signedIn))->toBe('2026-12-20 10:00:00')
        ->and($first($wrote))->toBe('2026-12-05 08:00:00')
        ->and($first($session))->toBe('2026-12-10 09:30:00')
        ->and($first($never))->toBeNull('never signed in: not activated');
});
