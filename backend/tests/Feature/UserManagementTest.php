<?php

use App\Models\User;
use Database\Seeders\DevFamilySeeder;
use Laravel\Sanctum\PersonalAccessToken;

beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->admin = User::factory()->admin()->create();
});

it('lists users for the admin only', function () {
    User::factory()->member()->create();
    $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/users')
        ->assertOk()->assertJsonCount(2, 'data')
        ->assertJsonStructure(['data' => [['id', 'name', 'phone', 'role', 'role_label', 'scope_label', 'is_active', 'branch_root_person_id', 'linked_person_id', 'last_login_at', 'last_seen_at']]]);
    $this->actingAs(User::factory()->supervisor(4)->create(), 'sanctum')->getJson('/api/v1/users')->assertStatus(403);
});

it('invites a supervisor with a branch', function () {
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/users', [
        'name' => 'مشرف', 'phone' => '+218911112222', 'role' => 'branch_supervisor',
        'branch_root_person_id' => 5, 'password' => 'temp12345',
    ])->assertCreated()->assertJsonPath('scope_label', 'فرع مختار');
});

// Found on the emulator: the create response had is_active = null (DB default
// not loaded), which the app could not parse, so the invite sheet never closed.
it('returns the complete account on create', function () {
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/users', [
        'name' => 'عضو', 'phone' => '+218911113333', 'role' => 'member', 'password' => 'temp12345',
    ])->assertCreated()
        ->assertJsonPath('is_active', true)
        ->assertJsonPath('role', 'member');
});

it('requires a branch for supervisors', function () {
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/users', [
        'name' => 'مشرف', 'phone' => '+218911112223', 'role' => 'branch_supervisor', 'password' => 'temp12345',
    ])->assertStatus(422)->assertJsonPath('errors.branch_root_person_id.0', 'يجب تحديد الفرع للمشرف.');
});

it('rejects duplicate phones', function () {
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/users', [
        'name' => 'أ', 'phone' => $this->admin->phone, 'role' => 'member', 'password' => 'temp12345',
    ])->assertStatus(422)->assertJsonValidationErrors('phone');
});

it('updates role and deactivates, revoking tokens', function () {
    $u = User::factory()->member()->create();
    $u->createToken('phone');

    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/users/{$u->id}", ['is_active' => false])
        ->assertOk()->assertJsonPath('is_active', false);
    expect(PersonalAccessToken::where('tokenable_id', $u->id)->count())->toBe(0);

    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/users/{$u->id}", ['role' => 'super_admin'])
        ->assertOk()->assertJsonPath('role', 'super_admin');
});

it('protects the last active super admin', function () {
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/users/{$this->admin->id}", ['role' => 'member'])
        ->assertStatus(422)->assertJsonPath('message', 'لا يمكن إزالة آخر مدير أعلى نشط.');
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/users/{$this->admin->id}", ['is_active' => false])
        ->assertStatus(422);

    User::factory()->admin()->create();
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/users/{$this->admin->id}", ['role' => 'member'])->assertOk();
});

it('never returns the password', function () {
    $body = $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/users')->getContent();
    expect($body)->not->toContain('password');
});
