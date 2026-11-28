<?php

use App\Models\User;
use Database\Seeders\DevFamilySeeder;
use Illuminate\Support\Facades\RateLimiter;

beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    RateLimiter::clear('login');
});

function login(string $phone, string $password = 'secret123')
{
    return test()->postJson('/api/v1/auth/login', ['phone' => $phone, 'password' => $password, 'device_name' => 'test']);
}

it('logs in with phone and password and returns a token and profile', function () {
    User::factory()->admin()->create(['phone' => '+218910000000', 'password' => 'secret123', 'linked_person_id' => 7]);

    login('+218910000000')
        ->assertOk()
        ->assertJsonStructure(['token', 'user' => ['id', 'name', 'phone', 'role', 'role_label', 'scope_label', 'capabilities']])
        ->assertJsonPath('user.role', 'super_admin')
        ->assertJsonPath('user.role_label', 'الإدارة العليا')
        ->assertJsonPath('user.scope_label', 'كامل الشجرة')
        ->assertJsonPath('user.linked_person_id', 7)
        ->assertJsonPath('user.capabilities.merge', true);
});

it('rejects a wrong password in Arabic', function () {
    User::factory()->create(['phone' => '+218910000009', 'password' => 'secret123']);

    login('+218910000009', 'nope')
        ->assertStatus(422)
        ->assertJsonPath('message', 'بيانات الدخول غير صحيحة.');
});

it('throttles after five failed attempts', function () {
    User::factory()->create(['phone' => '+218910000008', 'password' => 'secret123']);
    foreach (range(1, 5) as $_) {
        login('+218910000008', 'bad')->assertStatus(422);
    }
    login('+218910000008', 'bad')->assertStatus(429)
        ->assertJsonPath('message', 'محاولات كثيرة، حاول لاحقاً.');
});

it('refuses inactive accounts', function () {
    User::factory()->create(['phone' => '+218910000007', 'password' => 'secret123', 'is_active' => false]);
    login('+218910000007')->assertStatus(403)->assertJsonPath('message', 'الحساب موقوف.');
});

it('requires a token for me', function () {
    $this->getJson('/api/v1/me')->assertStatus(401)->assertJsonPath('message', 'يرجى تسجيل الدخول.');
    $this->get('/api/v1/me')->assertStatus(401)->assertJsonPath('message', 'يرجى تسجيل الدخول.');
    $this->getJson('/api/v1/nope')->assertStatus(404)->assertJsonPath('message', 'العنصر غير موجود.');
});

it('names the supervisor branch after its root person', function () {
    $u = User::factory()->supervisor(4)->create();
    $this->actingAs($u, 'sanctum')->getJson('/api/v1/me')
        ->assertOk()
        ->assertJsonPath('scope_label', 'فرع سالم')
        ->assertJsonPath('branch_root_person_id', 4)
        ->assertJsonPath('capabilities.view_sensitive', true)
        ->assertJsonPath('capabilities.approve', false);
});

it('logs out by revoking the current token', function () {
    User::factory()->create(['phone' => '+218910000006', 'password' => 'secret123']);
    $token = login('+218910000006')->json('token');

    $this->withToken($token)->postJson('/api/v1/auth/logout')->assertNoContent();
    expect(\Laravel\Sanctum\PersonalAccessToken::count())->toBe(0);
});

it('changes the password when the current one is right', function () {
    $u = User::factory()->create(['password' => 'secret123']);
    $this->actingAs($u, 'sanctum')->putJson('/api/v1/me/password', [
        'current_password' => 'wrong', 'password' => 'newpass123', 'password_confirmation' => 'newpass123',
    ])->assertStatus(422)->assertJsonValidationErrors('current_password');

    $this->actingAs($u, 'sanctum')->putJson('/api/v1/me/password', [
        'current_password' => 'secret123', 'password' => 'newpass123', 'password_confirmation' => 'newpass123',
    ])->assertNoContent();
    expect(\Illuminate\Support\Facades\Hash::check('newpass123', $u->fresh()->password))->toBeTrue();
});

it('creates an admin from the console', function () {
    $this->artisan('nasab:create-admin', ['name' => 'المدير', 'phone' => '+218910001111', '--password' => 'secret123'])
        ->assertSuccessful();
    expect(User::where('phone', '+218910001111')->first()->isSuperAdmin())->toBeTrue();
});

it('returns Arabic validation messages', function () {
    $this->postJson('/api/v1/auth/login', [])
        ->assertStatus(422)
        ->assertJsonPath('errors.phone.0', 'حقل رقم الهاتف مطلوب.');
});
