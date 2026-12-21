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
        ->assertJsonStructure(['data' => [['id', 'name', 'phone', 'role', 'role_label', 'scope_label', 'is_active', 'branch_root_person_id', 'linked_person_id', 'view_scope', 'view_root_person_id', 'view_branch_person_id', 'last_login_at', 'last_seen_at']]]);
    $this->actingAs(User::factory()->supervisor(4)->create(), 'sanctum')->getJson('/api/v1/users')->assertStatus(403);
});

// Owner, 2026-12-21: a subscriber is a person of the tree, and adds in his own branch.
it('registers a subscriber who adds in his own branch', function () {
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/users', [
        'name' => 'مختار', 'phone' => '0911112222', 'role' => 'branch_supervisor',
        'linked_person_id' => 5, 'branch_root_person_id' => 3,
    ])->assertCreated()
        ->assertJsonPath('phone', '+218911112222')
        ->assertJsonPath('branch_root_person_id', 5)
        ->assertJsonPath('role_label', 'يضيف مباشرة')
        ->assertJsonPath('scope_label', 'يرى الشجرة كاملة');
});

// Found on the emulator: the create response had is_active = null (DB default
// not loaded), which the app could not parse, so the invite sheet never closed.
it('returns the complete account on create', function () {
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/users', [
        'name' => 'عضو', 'phone' => '+218911113333', 'role' => 'member', 'linked_person_id' => 6,
    ])->assertCreated()
        ->assertJsonPath('is_active', true)
        ->assertJsonPath('role', 'member')
        ->assertJsonPath('view_scope', 'all');
});

it('refuses anyone but a super admin who is not a person of the tree', function () {
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/users', [
        'name' => 'مشرف', 'phone' => '+218911112223', 'role' => 'branch_supervisor',
    ])->assertStatus(422)->assertJsonPath('errors.linked_person_id.0', 'اختر اسم المشترك من الشجرة.');
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/users', [
        'name' => 'مدير', 'phone' => '+218911112224', 'role' => 'super_admin',
    ])->assertCreated()->assertJsonPath('scope_label', 'كامل الشجرة');
});

it('takes a ceiling that is one of his own ancestors', function () {
    $post = fn (array $f) => $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/users', [
        'name' => 'المهدي', 'phone' => '+218911114444', 'role' => 'viewer', 'linked_person_id' => 7, ...$f,
    ]);
    $post(['view_scope' => 'line'])->assertStatus(422)->assertJsonPath('errors.view_root_person_id.0', 'اختر الجد الذي يرى نسبه حتى يبلغه.');
    // مختار (5) is not of his line: 7 → 6 → 4 → 3.
    $post(['view_scope' => 'line', 'view_root_person_id' => 5])->assertStatus(422)->assertJsonPath('errors.view_root_person_id.0', 'هذا الاسم ليس من أجداده.');
    $post(['view_scope' => 'line', 'view_root_person_id' => 3])->assertCreated()
        ->assertJsonPath('view_root_person_id', 3)
        ->assertJsonPath('branch_root_person_id', null)
        ->assertJsonPath('role_label', 'عرض فقط')
        ->assertJsonPath('scope_label', 'يرى نسبه حتى برعاص وذريته');
});

// Owner, 2026-12-22: wider, step by step: his brothers, his uncles, and so on.
it('opens the branches of one of his line up to the ceiling, step by step', function () {
    $phone = 20;
    $post = function (array $f) use (&$phone) {
        return $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/users', [
            'name' => 'المهدي', 'phone' => '+2189111144'.($phone++), 'role' => 'viewer', 'linked_person_id' => 7,
            'view_scope' => 'line', 'view_root_person_id' => 3, ...$f,
        ]);
    };
    // 7 → 6 → 4 → 3.
    $post(['view_branch_person_id' => 6])->assertCreated()
        ->assertJsonPath('view_branch_person_id', 6)
        ->assertJsonPath('scope_label', 'يرى نسبه حتى برعاص وإخوته وفروعهم');
    $post(['view_branch_person_id' => 4])->assertCreated()->assertJsonPath('scope_label', 'يرى نسبه حتى برعاص وأعمامه وفروعهم');
    $post(['view_branch_person_id' => 3])->assertCreated()->assertJsonPath('scope_label', 'يرى نسبه حتى برعاص وأعمام أبيه وفروعهم');
    // Himself is his own: kept as none.
    $post(['view_branch_person_id' => 7])->assertCreated()->assertJsonPath('view_branch_person_id', null)
        ->assertJsonPath('scope_label', 'يرى نسبه حتى برعاص وذريته');
    // Not of his line, or above the ceiling.
    $post(['view_branch_person_id' => 5])->assertStatus(422)->assertJsonPath('errors.view_branch_person_id.0', 'هذا الاسم ليس من أجداده.');
    $post(['view_root_person_id' => 4, 'view_branch_person_id' => 3])->assertStatus(422)
        ->assertJsonPath('errors.view_branch_person_id.0', 'الفروع التي يراها لا تعلو الجد الذي يرى نسبه حتى يبلغه.');
    // The whole tree has no branch.
    $post(['view_scope' => 'all', 'view_branch_person_id' => 3])->assertCreated()->assertJsonPath('view_branch_person_id', null);
});

// An app of Build 52 or older changes the ceiling without knowing the branch:
// a branch left above it goes back to his own, and is never refused or kept.
it('narrows a branch the ceiling no longer covers', function () {
    $u = User::factory()->create(['role' => 'viewer', 'linked_person_id' => 7, 'view_scope' => 'line', 'view_root_person_id' => 3, 'view_branch_person_id' => 3]);
    $u->createToken('phone');
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/users/{$u->id}", ['view_root_person_id' => 4])->assertOk()
        ->assertJsonPath('view_branch_person_id', null);
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/users/{$u->id}", ['view_branch_person_id' => 6])->assertOk()
        ->assertJsonPath('view_branch_person_id', 6);
    // What he sees changed each time: his devices reload.
    expect(PersonalAccessToken::where('tokenable_id', $u->id)->count())->toBe(0);
    $u->createToken('phone');
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/users/{$u->id}", ['view_branch_person_id' => 4])->assertOk();
    expect(PersonalAccessToken::where('tokenable_id', $u->id)->count())->toBe(0);
});

it('rejects duplicate phones, in any form', function () {
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/users', [
        'name' => 'أ', 'phone' => '+218911115555', 'role' => 'member', 'linked_person_id' => 6,
    ])->assertCreated();
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/users', [
        'name' => 'ب', 'phone' => '091 111 5555', 'role' => 'member', 'linked_person_id' => 6,
    ])->assertStatus(422)->assertJsonPath('errors.phone.0', 'رقم الهاتف مستخدم لحساب آخر.');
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

it('revokes tokens when what the account sees changes', function () {
    $u = User::factory()->member()->create(['linked_person_id' => 7, 'branch_root_person_id' => 7]);
    $u->createToken('phone');
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/users/{$u->id}", ['view_scope' => 'line', 'view_root_person_id' => 4])->assertOk();
    expect(PersonalAccessToken::where('tokenable_id', $u->id)->count())->toBe(0);

    $u->createToken('phone');
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/users/{$u->id}", ['view_root_person_id' => 6])->assertOk();
    expect(PersonalAccessToken::where('tokenable_id', $u->id)->count())->toBe(0);
});

it('protects the last active super admin', function () {
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/users/{$this->admin->id}", ['role' => 'member'])
        ->assertStatus(422)->assertJsonPath('message', 'لا يمكن إزالة آخر مدير أعلى نشط.');
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/users/{$this->admin->id}", ['is_active' => false])
        ->assertStatus(422);

    User::factory()->admin()->create();
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/users/{$this->admin->id}", ['role' => 'member', 'linked_person_id' => 6])->assertOk();
});

it('never returns the password', function () {
    $body = $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/users')->getContent();
    expect($body)->not->toContain('password');
});
