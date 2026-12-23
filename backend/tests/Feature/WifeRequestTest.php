<?php

use App\Models\AuditLog;
use App\Models\ChangeRequest;
use App\Models\Marriage;
use App\Models\Person;
use App\Models\User;
use App\Services\MarriageWriter;
use App\Services\TreeVersion;
use Database\Seeders\DevFamilySeeder;

// Owner, 2026-12-23: «اظافة وتعديل اسم زوجته او زوجة ثانية» for a member, with
// the administration's approval, as his sons and daughters are.
beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->admin = User::factory()->admin()->create();
    // سالم (4) and his line: عبدالله (6), المهدي (7).
    $this->member = User::factory()->member()->create(['branch_root_person_id' => 4, 'linked_person_id' => 4]);
});

function approveRequest(int $id)
{
    return test()->actingAs(test()->admin, 'sanctum')->postJson("/api/v1/change-requests/{$id}/approve");
}

it('sends a member\'s new wife for approval, and adds nothing yet', function () {
    $tree = app(TreeVersion::class)->current();
    $res = $this->actingAs($this->member, 'sanctum')
        ->postJson('/api/v1/persons/6/marriages', ['wife_name' => 'زوجة ثانية', 'origin_type' => 'outside', 'wife_info' => 'القبيلة: العبيدات'])
        ->assertStatus(202)
        ->assertJsonPath('message', 'تم إرسال الطلب إلى قائمة الاعتماد المركزي.');

    $cr = ChangeRequest::find($res->json('change_request.id'));
    expect($cr->type->value)->toBe('wife_add')
        ->and($cr->person_id)->toBe(6)
        ->and($cr->payload)->toMatchArray(['wife_name' => 'زوجة ثانية', 'origin_type' => 'outside'])
        ->and(Marriage::where('husband_id', 6)->count())->toBe(1)
        ->and(app(TreeVersion::class)->current())->toBe($tree);
});

it('adds the wife once approved, after his other wives', function () {
    $id = $this->actingAs($this->member, 'sanctum')
        ->postJson('/api/v1/persons/6/marriages', ['wife_name' => 'زوجة ثانية', 'origin_type' => 'outside'])
        ->json('change_request.id');

    $res = approveRequest($id)->assertOk()
        ->assertJsonPath('status', 'approved')
        ->assertJsonPath('resulting_person_id', null);

    $m = Marriage::find($res->json('resulting_marriage_id'));
    expect($m->husband_id)->toBe(6)
        ->and($m->wife_name)->toBe('زوجة ثانية')
        ->and($m->order)->toBe(2)
        ->and(AuditLog::where('action', 'marriage.created')->where('subject_id', $m->id)->exists())->toBeTrue();
});

it('names the marriage again to a second approval', function () {
    $id = $this->actingAs($this->member, 'sanctum')
        ->postJson('/api/v1/persons/6/marriages', ['wife_name' => 'زوجة ثانية', 'origin_type' => 'outside'])->json('change_request.id');
    $made = approveRequest($id)->json('resulting_marriage_id');

    approveRequest($id)->assertStatus(409)
        ->assertJsonPath('status', 'approved')
        ->assertJsonPath('resulting_marriage_id', $made);
    expect(Marriage::where('husband_id', 6)->count())->toBe(2);
});

it('links a wife of the family, and checks the link again when approving', function () {
    $daughter = Person::create(['first_name' => 'زينب', 'gender' => 'female', 'father_id' => 5]);
    $id = $this->actingAs($this->member, 'sanctum')
        ->postJson('/api/v1/persons/7/marriages', ['wife_name' => 'زينب بنت مختار', 'origin_type' => 'inside', 'wife_id' => $daughter->id])
        ->assertStatus(202)->json('change_request.id');
    // Meanwhile she was linked to him in another batn.
    $this->actingAs($this->admin, 'sanctum')
        ->postJson('/api/v1/persons/7/marriages', ['wife_name' => 'زينب', 'origin_type' => 'inside', 'wife_id' => $daughter->id])
        ->assertCreated();

    approveRequest($id)->assertStatus(422)->assertJsonPath('errors.wife_id.0', 'هذه الزوجة مرتبطة بهذا الزوج في بطن آخر.');
    expect(ChangeRequest::find($id)->status->value)->toBe('pending');
});

it('keeps a member to his own branch', function () {
    $this->actingAs($this->member, 'sanctum')
        ->postJson('/api/v1/persons/8/marriages', ['wife_name' => 'أ', 'origin_type' => 'outside'])
        ->assertStatus(403);
    $this->putJson('/api/v1/marriages/104', ['version' => 1, 'wife_name' => 'أ'])->assertStatus(403);
    $this->actingAs(User::factory()->create(['role' => 'viewer']), 'sanctum')
        ->postJson('/api/v1/persons/6/marriages', ['wife_name' => 'أ', 'origin_type' => 'outside'])
        ->assertStatus(403);
    expect(ChangeRequest::count())->toBe(0);
});

it('sends a corrected wife\'s name for approval, with the name as it is to the approver', function () {
    $id = $this->actingAs($this->member, 'sanctum')
        ->putJson('/api/v1/marriages/103', ['version' => 1, 'wife_name' => 'فاطمة سالم'])
        ->assertStatus(202)
        ->json('change_request.id');

    $cr = ChangeRequest::find($id);
    expect($cr->type->value)->toBe('wife_edit')
        ->and($cr->person_id)->toBe(6)
        ->and($cr->payload)->toBe(['marriage_id' => 103, 'wife_name' => 'فاطمة سالم'])
        ->and($cr->base_version)->toBe(1)
        ->and(Marriage::find(103)->wife_name)->toBe('أسرة الكريمة (مصاهرة)');

    $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/change-requests?status=pending')
        ->assertJsonPath('data.0.current', ['wife_name' => 'أسرة الكريمة (مصاهرة)']);
    $this->actingAs($this->member, 'sanctum')->getJson('/api/v1/change-requests')
        ->assertJsonPath('data.0.current', null);

    approveRequest($id)->assertOk()->assertJsonPath('resulting_marriage_id', 103);
    expect(Marriage::find(103))->wife_name->toBe('فاطمة سالم')->version->toBe(2);
});

it('leaves what is written about a wife and her own record to direct writers', function () {
    $this->actingAs($this->member, 'sanctum')
        ->putJson('/api/v1/marriages/103', ['version' => 1, 'wife_info' => 'أ'])
        ->assertStatus(403)->assertJsonPath('message', MarriageWriter::DIRECT_ONLY);
    $this->putJson('/api/v1/marriages/103', ['version' => 1, 'wife_name' => 'أ', 'wife_id' => null])
        ->assertStatus(403);
    $this->putJson('/api/v1/marriages/103', ['version' => 5, 'wife_name' => 'أ'])->assertStatus(409);
    expect(ChangeRequest::count())->toBe(0);
});

it('renames the record made from an outside wife\'s name with her', function () {
    $own = Person::create(['first_name' => 'أسرة الكريمة (مصاهرة)', 'gender' => 'female']);
    Marriage::whereKey(103)->update(['wife_id' => $own->id]);
    $id = $this->actingAs($this->member, 'sanctum')
        ->putJson('/api/v1/marriages/103', ['version' => 1, 'wife_name' => 'كريمة'])->json('change_request.id');

    approveRequest($id)->assertOk();
    expect($own->fresh()->first_name)->toBe('كريمة');
});

it('warns when the wife was changed after the request', function () {
    $id = $this->actingAs($this->member, 'sanctum')
        ->putJson('/api/v1/marriages/103', ['version' => 1, 'wife_name' => 'ب'])->json('change_request.id');
    $this->actingAs($this->admin, 'sanctum')->putJson('/api/v1/marriages/103', ['version' => 1, 'wife_info' => 'أ'])->assertOk();

    approveRequest($id)->assertOk()->assertJsonPath('warning', 'تم تعديل السجل بعد تقديم الطلب');
    expect(Marriage::find(103))->wife_name->toBe('ب')->wife_info->toBe('أ');
});

it('corrects a daughter\'s name where she is a wife when her rename is approved', function () {
    $daughter = Person::create(['first_name' => 'خديجة', 'gender' => 'female', 'father_id' => 6]);
    $m = Marriage::create(['husband_id' => 8, 'wife_name' => 'خديجة بنت عبدالله', 'wife_id' => $daughter->id, 'origin_type' => 'inside', 'order' => 2]);
    $id = $this->actingAs($this->member, 'sanctum')
        ->putJson("/api/v1/persons/{$daughter->id}", ['version' => 1, 'first_name' => 'خدوجة'])->json('change_request.id');

    approveRequest($id)->assertOk();
    expect($daughter->fresh()->first_name)->toBe('خدوجة')
        ->and($m->fresh()->wife_name)->toBe('خدوجة بنت عبدالله');
});

it('moves a wife proposed for a duplicate to the record kept by a merge', function () {
    $member = User::factory()->member()->create(['branch_root_person_id' => 3, 'linked_person_id' => 3]);
    $id = $this->actingAs($member, 'sanctum')
        ->postJson('/api/v1/persons/10/marriages', ['wife_name' => 'أم سالم', 'origin_type' => 'outside'])->json('change_request.id');
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons/10/merge', ['target_id' => 4])->assertOk();

    expect(ChangeRequest::find($id)->person_id)->toBe(4);
    $m = Marriage::find(approveRequest($id)->assertOk()->json('resulting_marriage_id'));
    expect($m->husband_id)->toBe(4);
});

it('closes the requests about a deleted husband', function () {
    $id = $this->actingAs($this->member, 'sanctum')
        ->postJson('/api/v1/persons/7/marriages', ['wife_name' => 'أ', 'origin_type' => 'outside'])->json('change_request.id');
    $this->actingAs($this->admin, 'sanctum')->deleteJson('/api/v1/persons/7', ['known' => [7]])->assertOk();

    expect(ChangeRequest::find($id)->status->value)->toBe('rejected');
});
