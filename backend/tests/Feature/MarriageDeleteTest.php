<?php

use App\Enums\ChangeRequestStatus;
use App\Models\AuditLog;
use App\Models\ChangeRequest;
use App\Models\Marriage;
use App\Models\Person;
use App\Models\User;
use App\Services\MarriageWriter;
use App\Services\TreeVersion;
use Database\Seeders\DevFamilySeeder;
use Illuminate\Support\Str;

// Owner, 2026-12-26: «عمل امكانية لحذف زوجة … اجعل الحذف للزوجة الغير مرتبطة
// بابناء فقط اما اذا ارتبط بها ابناء فلا يتم الحذف».
beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->admin = User::factory()->admin()->create();
    // A second wife of خالد (9), added by mistake: no children.
    $this->wrong = Marriage::create(['husband_id' => 9, 'wife_name' => 'زوجة بالخطأ', 'origin_type' => 'outside', 'order' => 2]);
    $this->drop = fn (User $u, int $id, array $headers = []) => test()->actingAs($u, 'sanctum')
        ->deleteJson("/api/v1/marriages/{$id}", [], $headers);
});

it('deletes a wife with no children, and the delta says so', function () {
    $v = app(TreeVersion::class)->current();
    ($this->drop)($this->admin, $this->wrong->id)
        ->assertOk()
        ->assertJsonPath('message', 'تم حذف الزوجة.')
        ->assertJsonPath('wife_record_deleted', false);

    expect(Marriage::find($this->wrong->id))->toBeNull()
        ->and(Marriage::withTrashed()->find($this->wrong->id))->not->toBeNull()
        ->and(AuditLog::where('action', 'marriage.deleted')->where('subject_id', $this->wrong->id)->exists())->toBeTrue()
        ->and(app(TreeVersion::class)->current())->toBeGreaterThan($v);

    $this->actingAs($this->admin, 'sanctum')->getJson("/api/v1/tree/changes?since={$v}")
        ->assertOk()
        ->assertJsonPath('deleted.marriages', [$this->wrong->id]);
});

it('refuses a wife who has children, and keeps her', function () {
    // أسرة طرابلس (104) is خالد's mother.
    ($this->drop)($this->admin, 104)
        ->assertStatus(422)
        ->assertJsonPath('message', MarriageWriter::HAS_CHILDREN);
    expect(Marriage::find(104))->not->toBeNull();

    // Even one child, whoever entered him.
    Person::create(['first_name' => 'ابن', 'gender' => 'male', 'father_id' => 9, 'marriage_id' => $this->wrong->id]);
    ($this->drop)($this->admin, $this->wrong->id)->assertStatus(422);
    expect(Marriage::find($this->wrong->id))->not->toBeNull();
});

it('is the super admin\'s alone', function () {
    $supervisor = User::factory()->supervisor(3)->create();
    $member = User::factory()->member()->create(['branch_root_person_id' => 8, 'linked_person_id' => 8]);
    foreach ([$supervisor, $member] as $u) {
        ($this->drop)($u, $this->wrong->id)
            ->assertStatus(403)
            ->assertJsonPath('message', MarriageWriter::DELETE_ADMIN_ONLY);
    }
    expect(Marriage::find($this->wrong->id))->not->toBeNull();
});

it('takes her own record when it was hers alone, never a daughter of the family', function () {
    $alone = Person::create(['first_name' => 'هند', 'gender' => 'female']);
    $this->wrong->forceFill(['wife_id' => $alone->id])->save();
    ($this->drop)($this->admin, $this->wrong->id)->assertOk()->assertJsonPath('wife_record_deleted', true);
    expect(Person::find($alone->id))->toBeNull()
        ->and(AuditLog::where('action', 'person.deleted')->where('subject_id', $alone->id)->exists())->toBeTrue();

    // A daughter of the family (her father is in the tree) stays.
    $daughter = Person::create(['first_name' => 'مريم', 'gender' => 'female', 'father_id' => 5]);
    $other = Marriage::create(['husband_id' => 9, 'wife_id' => $daughter->id, 'wife_name' => 'مريم بنت مختار', 'origin_type' => 'inside', 'order' => 3]);
    ($this->drop)($this->admin, $other->id)->assertOk()->assertJsonPath('wife_record_deleted', false);
    expect(Person::find($daughter->id))->not->toBeNull();

    // So does a record that is the wife of another too.
    $twice = Person::create(['first_name' => 'سعاد', 'gender' => 'female']);
    $a = Marriage::create(['husband_id' => 9, 'wife_id' => $twice->id, 'wife_name' => 'سعاد', 'origin_type' => 'outside', 'order' => 4]);
    Marriage::create(['husband_id' => 8, 'wife_id' => $twice->id, 'wife_name' => 'سعاد', 'origin_type' => 'outside', 'order' => 2]);
    ($this->drop)($this->admin, $a->id)->assertOk()->assertJsonPath('wife_record_deleted', false);
    expect(Person::find($twice->id))->not->toBeNull();
});

it('closes the proposals about her', function () {
    $member = User::factory()->member()->create(['branch_root_person_id' => 8, 'linked_person_id' => 8]);
    $id = $this->actingAs($member, 'sanctum')
        ->putJson("/api/v1/marriages/{$this->wrong->id}", ['wife_name' => 'اسم آخر', 'version' => $this->wrong->fresh()->version])
        ->assertStatus(202)->json('change_request.id');

    // A son proposed under her could no longer be placed: closed too.
    $son = $this->actingAs($member, 'sanctum')
        ->postJson('/api/v1/persons', ['first_name' => 'يوسف', 'gender' => 'male', 'father_id' => 9, 'marriage_id' => $this->wrong->id])
        ->assertStatus(202)->json('change_request.id');

    ($this->drop)($this->admin, $this->wrong->id)->assertOk();
    foreach ([$id, $son] as $closed) {
        $cr = ChangeRequest::find($closed);
        expect($cr->status)->toBe(ChangeRequestStatus::Rejected)
            ->and($cr->review_note)->toBe('حُذفت الزوجة من الشجرة.');
    }
});

it('answers a repeated delete as the first time', function () {
    $key = (string) Str::uuid();
    ($this->drop)($this->admin, $this->wrong->id, ['Idempotency-Key' => $key])->assertOk();
    ($this->drop)($this->admin, $this->wrong->id, ['Idempotency-Key' => $key])
        ->assertOk()->assertJsonPath('message', 'تم حذف الزوجة.');
    ($this->drop)($this->admin, $this->wrong->id)->assertNotFound();
});
