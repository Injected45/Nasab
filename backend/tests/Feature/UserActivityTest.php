<?php

use App\Models\Person;
use App\Models\User;
use Database\Seeders\DevFamilySeeder;
use Illuminate\Support\Facades\DB;

beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->admin = User::factory()->admin()->create();
    $this->member = User::factory()->member()->create();
});

/** What the admin sees about [$user]. */
function activityOf(User $user)
{
    return test()->actingAs(test()->admin, 'sanctum')->getJson("/api/v1/users/{$user->id}/activity")->assertOk();
}

it('records when an account last used the app, not on every request', function () {
    expect($this->member->last_seen_at)->toBeNull();

    $this->actingAs($this->member, 'sanctum')->getJson('/api/v1/me')->assertOk();
    $first = $this->member->fresh()->last_seen_at;
    expect($first)->not->toBeNull();

    $this->travel(2)->minutes();
    $this->actingAs($this->member->fresh(), 'sanctum')->getJson('/api/v1/me')->assertOk();
    expect($this->member->fresh()->last_seen_at->equalTo($first))->toBeTrue();

    $this->travel(10)->minutes();
    $this->actingAs($this->member->fresh(), 'sanctum')->getJson('/api/v1/me')->assertOk();
    expect($this->member->fresh()->last_seen_at->gt($first))->toBeTrue();

    $row = collect($this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/users')->json('data'))
        ->firstWhere('id', $this->member->id);
    expect($row['last_seen_at'])->not->toBeNull();
});

it('lists what a member proposed, with what became of it, and no private values', function () {
    $this->actingAs($this->member, 'sanctum')->postJson('/api/v1/persons', [
        'first_name' => 'سالم', 'gender' => 'male', 'father_id' => 7, 'phone' => '+218917770000',
    ])->assertStatus(202);
    $this->actingAs($this->member, 'sanctum')->putJson('/api/v1/persons/7', [
        'nickname' => 'الكبير', 'version' => Person::find(7)->version,
    ])->assertStatus(202);

    $response = activityOf($this->member)->assertJsonCount(2, 'data');
    $items = collect($response->json('data'))->keyBy('action');
    expect($items['request.add']['status'])->toBe('pending')
        ->and($items['request.add']['person_name'])->toStartWith('سالم بن ')
        ->and($items['request.edit']['person_id'])->toBe(7)
        ->and($items['request.edit']['fields'])->toBe(['nickname']);
    expect($response->getContent())->not->toContain('+218917770000');
    expect($response->json('meta'))->toBe(['added' => 0, 'edited' => 0, 'pending' => 2, 'truncated' => false]);

    $id = DB::table('change_requests')->where('type', 'add')->value('id');
    $this->actingAs($this->admin, 'sanctum')->postJson("/api/v1/change-requests/{$id}/approve")->assertOk();

    $add = collect(activityOf($this->member)->json('data'))->firstWhere('action', 'request.add');
    expect($add['status'])->toBe('approved')
        ->and($add['person_id'])->not->toBeNull()
        ->and($add['person_name'])->toStartWith('سالم بن ');
    activityOf($this->member)->assertJsonPath('meta.added', 1)->assertJsonPath('meta.pending', 1);
});

it('says when the list is cut, and still counts everything', function () {
    DB::table('audit_logs')->insert(array_fill(0, 101, [
        'user_id' => $this->member->id, 'action' => 'person.updated', 'subject_type' => 'person', 'subject_id' => 7,
    ]));

    activityOf($this->member)->assertJsonCount(100, 'data')
        ->assertJsonPath('meta.truncated', true)->assertJsonPath('meta.edited', 101);
});

it('lists direct additions, edits and events by name', function () {
    $new = $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons', [
        'first_name' => 'خالد', 'gender' => 'male', 'father_id' => 7,
    ])->assertCreated()->json('id');
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/persons/{$new}", [
        'nickname' => 'أبو علي', 'version' => Person::find($new)->version,
    ])->assertOk();
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/events', ['type' => 'gathering', 'title' => 'ملتقى العائلة'])
        ->assertCreated();

    $items = collect(activityOf($this->admin)->json('data'))->keyBy('action');
    expect($items['person.created']['person_id'])->toBe($new)
        ->and($items['person.created']['person_name'])->toStartWith('خالد بن ')
        ->and($items['person.updated']['fields'])->toBe(['nickname'])
        ->and($items['event.posted']['detail'])->toBe('ملتقى العائلة');
});

it('is for the top administration only', function () {
    $this->actingAs($this->member, 'sanctum')->getJson("/api/v1/users/{$this->admin->id}/activity")->assertStatus(403);
    $this->actingAs(User::factory()->supervisor(4)->create(), 'sanctum')
        ->getJson("/api/v1/users/{$this->member->id}/activity")->assertStatus(403);
});
