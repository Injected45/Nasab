<?php

use App\Models\AuditLog;
use App\Models\User;
use Database\Seeders\DevFamilySeeder;

beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->admin = User::factory()->admin()->create();
    $this->member = User::factory()->member()->create();
});

it('records exactly one row per mutation with the right action', function () {
    $this->actingAs($this->admin, 'sanctum');
    $id = $this->postJson('/api/v1/persons', ['first_name' => 'يوسف', 'father_id' => 7])->json('id');
    $this->putJson("/api/v1/persons/{$id}", ['bio' => 'نبذة', 'version' => 1])->assertOk();
    $this->postJson('/api/v1/persons/10/merge', ['target_id' => 4])->assertOk();

    $this->actingAs($this->member, 'sanctum');
    $cr = $this->postJson('/api/v1/persons', ['first_name' => 'زيد', 'father_id' => 7])->json('change_request.id');
    $this->actingAs($this->admin, 'sanctum')->postJson("/api/v1/change-requests/{$cr}/approve")->assertOk();

    expect(AuditLog::where('action', 'person.created')->where('subject_id', $id)->count())->toBe(1)
        ->and(AuditLog::where('action', 'person.updated')->where('subject_id', $id)->count())->toBe(1)
        ->and(AuditLog::where('action', 'person.merged')->count())->toBe(1)
        ->and(AuditLog::where('action', 'request.approved')->count())->toBe(1);
});

it('lists a person history for the admin', function () {
    $this->actingAs($this->admin, 'sanctum')->putJson('/api/v1/persons/9', ['bio' => 'جديد', 'version' => 1])->assertOk();

    $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/audit-logs?person_id=9')
        ->assertOk()
        ->assertJsonPath('data.0.action', 'person.updated')
        ->assertJsonPath('data.0.user.name', $this->admin->name)
        ->assertJsonPath('data.0.after.bio', 'جديد')
        ->assertJsonStructure(['data' => [['action', 'user' => ['id', 'name'], 'before', 'after', 'created_at']]]);
});

it('is admin only', function () {
    $this->actingAs($this->member, 'sanctum')->getJson('/api/v1/audit-logs')->assertStatus(403);
});

it('never stores passwords', function () {
    // Accounts have none any more (sign-in by WhatsApp code): one sent is not kept.
    $u = User::factory()->member()->create();
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/users/{$u->id}", ['password' => 'newsecret1'])->assertOk();
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/users', [
        'name' => 'أ', 'phone' => '+218911119999', 'role' => 'member', 'password' => 'temp12345', 'linked_person_id' => 6,
    ])->assertCreated();
    expect(User::query()->where('phone', '+218911119999')->value('password'))->toBeNull();

    foreach (AuditLog::all() as $log) {
        expect($log->before ?? [])->not->toHaveKey('password')
            ->and($log->after ?? [])->not->toHaveKey('password');
    }
});
