<?php

use App\Models\AuditLog;
use App\Models\Marriage;
use App\Models\User;
use Database\Seeders\DevFamilySeeder;

// Owner, 2026-12-19: adding a mother from outside the family has room for what
// is known of her (her four-part name, her tribe). She has no record of her own.

beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->info = "الاسم الرباعي: سعاد علي حسن سالم\nالقبيلة: العواقير";
});

it('keeps what is written about a wife when she is added, and sends it to every device', function () {
    $supervisor = User::factory()->supervisor(7)->create();
    $since = $this->actingAs($supervisor, 'sanctum')->getJson('/api/v1/tree/snapshot')->json('version');

    $id = $this->postJson('/api/v1/persons/7/marriages', [
        'wife_name' => 'سعاد', 'origin_type' => 'outside', 'wife_info' => $this->info,
    ])->assertCreated()->assertJsonPath('wife_info', $this->info)->json('id');

    $rows = collect($this->getJson("/api/v1/tree/changes?since={$since}")->assertOk()->json('marriages'));
    expect($rows->firstWhere('id', $id)['wife_info'])->toBe($this->info)
        ->and(collect($this->getJson('/api/v1/tree/snapshot')->json('marriages'))->firstWhere('id', $id)['wife_info'])->toBe($this->info);
});

it('edits and clears it like any field: versioned, synced and logged', function () {
    $admin = User::factory()->admin()->create();
    $since = $this->actingAs($admin, 'sanctum')->getJson('/api/v1/tree/snapshot')->json('version');

    $this->putJson('/api/v1/marriages/102', ['version' => 1, 'wife_info' => $this->info])
        ->assertOk()->assertJsonPath('wife_info', $this->info)->assertJsonPath('version', 2);
    expect(AuditLog::query()->latest('id')->first()->changedFields())->toBe(['wife_info'])
        ->and($this->getJson("/api/v1/tree/changes?since={$since}")->json('marriages.0.wife_info'))->toBe($this->info);

    $this->putJson('/api/v1/marriages/102', ['version' => 1, 'wife_info' => 'قديم'])->assertStatus(409);
    // a rename leaves it alone
    $this->putJson('/api/v1/marriages/102', ['version' => 2, 'wife_name' => 'سعاد'])->assertOk()->assertJsonPath('wife_info', $this->info);
    $this->putJson('/api/v1/marriages/102', ['version' => 3, 'wife_info' => null])->assertOk()->assertJsonPath('wife_info', null);
});

it('is optional, limited in length, and closed to members', function () {
    $admin = User::factory()->admin()->create();
    $this->actingAs($admin, 'sanctum')->postJson('/api/v1/persons/7/marriages', ['wife_name' => 'سعاد', 'origin_type' => 'outside'])
        ->assertCreated()->assertJsonPath('wife_info', null);
    $this->postJson('/api/v1/persons/7/marriages', [
        'wife_name' => 'سعاد', 'origin_type' => 'outside', 'wife_info' => str_repeat('ن', 2001),
    ])->assertStatus(422)->assertJsonValidationErrors('wife_info');

    $this->actingAs(User::factory()->member()->create(), 'sanctum')
        ->putJson('/api/v1/marriages/102', ['version' => 1, 'wife_info' => 'أ'])->assertStatus(403);
    expect(Marriage::find(102)->wife_info)->toBeNull();
});
