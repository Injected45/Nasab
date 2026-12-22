<?php

use App\Models\ChangeRequest;
use App\Models\Person;
use App\Models\User;
use App\Services\TreeVersion;
use Database\Seeders\DevFamilySeeder;
use Laravel\Sanctum\PersonalAccessToken;

beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->admin = User::factory()->admin()->create();
    $this->supervisor = User::factory()->supervisor(4)->create();
    $this->member = User::factory()->member()->create();
});

// Final review #1: clearing the father detaches a subtree from the branch.
it('refuses detaching a person from their father to non-admins', function () {
    $this->actingAs($this->supervisor, 'sanctum')->putJson('/api/v1/persons/7', ['father_id' => null, 'version' => 1])
        ->assertStatus(403)->assertJsonPath('message', 'فصل الشخص عن أبيه متاح للإدارة العليا فقط.');
    $this->actingAs($this->member, 'sanctum')->putJson('/api/v1/persons/9', ['father_id' => null, 'version' => 1])
        ->assertStatus(403);
    expect(Person::find(7)->father_id)->toBe(6);

    $this->actingAs($this->admin, 'sanctum')->putJson('/api/v1/persons/7', ['father_id' => null, 'marriage_id' => null, 'version' => 1])
        ->assertOk();
});

// Final review #4: an old edit must not point at a merged-away father.
it('re-points pending edits to the kept record on merge', function () {
    $cr = $this->actingAs($this->member, 'sanctum')
        ->putJson('/api/v1/persons/9', ['father_id' => 10, 'marriage_id' => null, 'version' => 1])->json('change_request.id');
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons/10/merge', ['target_id' => 4])->assertOk();

    expect(ChangeRequest::find($cr)->payload['father_id'])->toBe(4);
    $this->actingAs($this->admin, 'sanctum')->postJson("/api/v1/change-requests/{$cr}/approve")->assertOk();
    expect(Person::find(9)->father_id)->toBe(4);
});

it('refuses applying an edit whose father no longer exists', function () {
    $cr = $this->actingAs($this->member, 'sanctum')
        ->putJson('/api/v1/persons/9', ['father_id' => 10, 'marriage_id' => null, 'version' => 1])->json('change_request.id');
    // Deleted outside a merge (no re-pointing).
    Person::find(10)->delete();

    $this->actingAs($this->admin, 'sanctum')->postJson("/api/v1/change-requests/{$cr}/approve")
        ->assertStatus(422)->assertJsonPath('errors.father_id.0', 'الأب لم يعد موجوداً في الشجرة.');
    expect(Person::find(9)->father_id)->toBe(8);
});

// Final review #7: pending edits on a merged duplicate fail cleanly.
it('fails cleanly when approving an edit of a merged record', function () {
    $cr = $this->actingAs($this->member, 'sanctum')
        ->putJson('/api/v1/persons/10', ['bio' => 'تعديل', 'version' => 1])->json('change_request.id');
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons/10/merge', ['target_id' => 4])->assertOk();

    $this->actingAs($this->admin, 'sanctum')->postJson("/api/v1/change-requests/{$cr}/approve")
        ->assertStatus(422)->assertJsonPath('errors.person_id.0', 'السجل لم يعد موجوداً (ربما تم دمجه).');
    expect(ChangeRequest::find($cr)->status->value)->toBe('pending');
});

// Final review #2 (server side): after a role or branch change the device must
// reload the tree with the new privacy class. Since 2026-12-22 (owner) it does
// so on the same session: its old deltas answer 410, and nobody is signed out.
it('makes the devices reload when role or branch changes, without signing out', function () {
    $this->supervisor->createToken('phone');
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/users/{$this->supervisor->id}", ['role' => 'member', 'linked_person_id' => 4])->assertOk();
    expect(PersonalAccessToken::where('tokenable_id', $this->supervisor->id)->count())->toBe(1)
        ->and($this->supervisor->fresh()->tree_reset_version)->toBe(app(TreeVersion::class)->current());

    $this->member->createToken('phone');
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/users/{$this->member->id}", ['name' => 'اسم جديد'])->assertOk();
    expect(PersonalAccessToken::where('tokenable_id', $this->member->id)->count())->toBe(1)
        ->and($this->member->fresh()->tree_reset_version)->toBe(0);
});
