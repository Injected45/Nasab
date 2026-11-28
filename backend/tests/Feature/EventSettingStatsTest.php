<?php

use App\Models\Event;
use App\Models\User;
use Database\Seeders\DevFamilySeeder;

beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->admin = User::factory()->admin()->create();
    $this->supervisor = User::factory()->supervisor(4)->create();
    $this->member = User::factory()->member()->create();
});

it('lists events newest first', function () {
    $this->actingAs($this->member, 'sanctum')->getJson('/api/v1/events')
        ->assertOk()->assertJsonCount(3, 'data')
        ->assertJsonPath('data.0.title', 'إنا لله وإنا إليه راجعون')
        ->assertJsonStructure(['data' => [['id', 'type', 'title', 'details', 'event_date', 'author', 'can_delete', 'created_at']]]);
});

it('lets supervisors post events and refuses members', function () {
    $this->actingAs($this->supervisor, 'sanctum')->postJson('/api/v1/events', ['type' => 'gathering', 'title' => 'لقاء', 'details' => 'تفاصيل'])
        ->assertCreated()->assertJsonPath('title', 'لقاء')->assertJsonPath('can_delete', true);
    $this->actingAs($this->member, 'sanctum')->postJson('/api/v1/events', ['type' => 'gathering', 'title' => 'لقاء'])
        ->assertStatus(403);
});

it('requires an event title in Arabic', function () {
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/events', ['type' => 'gathering', 'title' => ''])
        ->assertStatus(422)->assertJsonPath('errors.title.0', 'يرجى كتابة عنوان للإشعار.');
});

it('lets the author or an admin delete an event', function () {
    $id = $this->actingAs($this->supervisor, 'sanctum')->postJson('/api/v1/events', ['type' => 'gathering', 'title' => 'لقاء'])->json('id');
    $other = User::factory()->supervisor(4)->create();
    $this->actingAs($other, 'sanctum')->deleteJson("/api/v1/events/{$id}")->assertStatus(403);
    $this->actingAs($this->admin, 'sanctum')->deleteJson("/api/v1/events/{$id}")->assertNoContent();
    expect(Event::find($id))->toBeNull();
});

it('reads and updates the privacy setting as super admin only', function () {
    $this->actingAs($this->member, 'sanctum')->getJson('/api/v1/settings')
        ->assertOk()->assertJsonPath('hide_sensitive_for_members', true);
    $this->actingAs($this->supervisor, 'sanctum')->putJson('/api/v1/settings', ['hide_sensitive_for_members' => false])
        ->assertStatus(403);

    $v = $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/tree/snapshot')->json('version');
    $this->actingAs($this->admin, 'sanctum')->putJson('/api/v1/settings', ['hide_sensitive_for_members' => false])
        ->assertOk()->assertJsonPath('hide_sensitive_for_members', false);

    // Snapshot contents change for members, so the tree version moves.
    expect($this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/tree/snapshot')->json('version'))->toBeGreaterThan($v);
    // Rows did not change, so a delta cannot express it: force a full reload.
    $this->actingAs($this->member, 'sanctum')->getJson("/api/v1/tree/changes?since={$v}")->assertStatus(410);
    \App\Support\SensitiveFields::flush();
    $this->actingAs($this->member, 'sanctum')->getJson('/api/v1/persons/6')->assertJsonPath('phone', '+218-91-0000001');
});

it('counts places for everyone regardless of privacy', function () {
    $res = collect($this->actingAs($this->member, 'sanctum')->getJson('/api/v1/stats/locations')->assertOk()->json('data'));
    expect($res->first())->toBe(['place' => 'البيضاء', 'count' => 4])
        ->and($res->firstWhere('place', 'طرابلس')['count'])->toBe(2);
});
