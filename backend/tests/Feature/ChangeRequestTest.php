<?php

use App\Models\AuditLog;
use App\Models\ChangeRequest;
use App\Models\Person;
use App\Models\User;
use Database\Seeders\DevFamilySeeder;

beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->admin = User::factory()->admin()->create();
    $this->member = User::factory()->member()->create();
    $this->other = User::factory()->member()->create();
});

function propose(User $u, array $body)
{
    return test()->actingAs($u, 'sanctum')->postJson('/api/v1/persons', $body)->json('change_request.id');
}

function proposeEdit(User $u, int $id, array $body)
{
    return test()->actingAs($u, 'sanctum')->putJson("/api/v1/persons/{$id}", $body)->json('change_request.id');
}

it('approves an addition into the tree', function () {
    $id = propose($this->member, ['first_name' => 'يوسف', 'father_id' => 7]);

    $res = $this->actingAs($this->admin, 'sanctum')->postJson("/api/v1/change-requests/{$id}/approve")
        ->assertOk()->assertJsonPath('status', 'approved');

    $cr = ChangeRequest::find($id);
    expect(Person::find($cr->resulting_person_id)->first_name)->toBe('يوسف')
        ->and($cr->reviewed_by)->toBe($this->admin->id)
        ->and(AuditLog::where('action', 'request.approved')->exists())->toBeTrue();
});

it('rejects with a note and creates nothing', function () {
    $id = propose($this->member, ['first_name' => 'زيد', 'father_id' => 7]);

    $this->actingAs($this->admin, 'sanctum')->postJson("/api/v1/change-requests/{$id}/reject", ['note' => 'مكرر'])
        ->assertOk()->assertJsonPath('status', 'rejected')->assertJsonPath('review_note', 'مكرر');
    expect(Person::where('first_name', 'زيد')->exists())->toBeFalse();
});

it('applies an approved edit', function () {
    $id = proposeEdit($this->member, 9, ['current_place' => 'مصراتة', 'version' => 1]);
    $this->actingAs($this->admin, 'sanctum')->postJson("/api/v1/change-requests/{$id}/approve")->assertOk();
    expect(Person::find(9)->current_place)->toBe('مصراتة');
});

it('warns when the record changed after the request', function () {
    $id = proposeEdit($this->member, 9, ['bio' => 'أ', 'version' => 1]);
    $this->actingAs($this->admin, 'sanctum')->putJson('/api/v1/persons/9', ['nickname' => 'ب', 'version' => 1])->assertOk();

    $this->actingAs($this->admin, 'sanctum')->postJson("/api/v1/change-requests/{$id}/approve")
        ->assertOk()->assertJsonPath('warning', 'تم تعديل السجل بعد تقديم الطلب');
});

it('re-checks cycles at approval time', function () {
    // Valid when proposed: 8 under 6. Then the tree changes so 6 is under 8.
    $id = proposeEdit($this->member, 8, ['father_id' => 6, 'marriage_id' => null, 'version' => 1]);
    $this->actingAs($this->admin, 'sanctum')->putJson('/api/v1/persons/6', ['father_id' => 9, 'marriage_id' => null, 'version' => 1])->assertOk();

    $this->actingAs($this->admin, 'sanctum')->postJson("/api/v1/change-requests/{$id}/approve")
        ->assertStatus(422)->assertJsonPath('errors.father_id.0', 'لا يمكن جعل أحد الذرية أباً لجده.');
    expect(ChangeRequest::find($id)->status->value)->toBe('pending');
});

it('lets only the super admin review', function () {
    $id = propose($this->member, ['first_name' => 'يوسف', 'father_id' => 7]);
    $this->actingAs($this->member, 'sanctum')->postJson("/api/v1/change-requests/{$id}/approve")
        ->assertStatus(403)->assertJsonPath('message', 'الاعتماد متاح للإدارة العليا فقط.');
});

it('refuses to process a request twice', function () {
    $id = propose($this->member, ['first_name' => 'يوسف', 'father_id' => 7]);
    $this->actingAs($this->admin, 'sanctum')->postJson("/api/v1/change-requests/{$id}/approve")->assertOk();
    $this->actingAs($this->admin, 'sanctum')->postJson("/api/v1/change-requests/{$id}/approve")
        ->assertStatus(409)->assertJsonPath('message', 'تمت معالجة هذا الطلب مسبقاً.');
});

it('lists all pending for the admin and only own for members', function () {
    propose($this->member, ['first_name' => 'أ', 'father_id' => 7]);
    propose($this->other, ['first_name' => 'ب', 'father_id' => 7]);

    $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/change-requests?status=pending')
        ->assertOk()->assertJsonCount(2, 'data')
        ->assertJsonPath('data.0.requested_by.name', $this->member->name);
    $this->actingAs($this->member, 'sanctum')->getJson('/api/v1/change-requests')
        ->assertJsonCount(1, 'data');
    $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/change-requests/count?status=pending')
        ->assertJsonPath('count', 2);
});

it('shows current values for an edit only to approvers', function () {
    proposeEdit($this->member, 6, ['phone' => '+218-91-9999999', 'version' => 1]);

    $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/change-requests')
        ->assertJsonPath('data.0.current.phone', '+218-91-0000001');
    $body = $this->actingAs($this->member, 'sanctum')->getJson('/api/v1/change-requests')->getContent();
    expect($body)->not->toContain('0000001');
});
