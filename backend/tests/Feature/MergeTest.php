<?php

use App\Models\AuditLog;
use App\Models\Marriage;
use App\Models\Person;
use App\Models\User;
use Database\Seeders\DevFamilySeeder;

beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->admin = User::factory()->admin()->create();
});

function merge(User $u, int $dup, int $target)
{
    return test()->actingAs($u, 'sanctum')->postJson("/api/v1/persons/{$dup}/merge", ['target_id' => $target]);
}

it('re-parents children and soft deletes the duplicate', function () {
    $child = Person::create(['first_name' => 'ابن المكرر', 'father_id' => 10]);

    merge($this->admin, 10, 4)->assertOk()
        ->assertJsonPath('message', 'تم دمج السجل المكرر ونقل كافة التفرعات بنجاح.')
        ->assertJsonPath('target.id', 4);

    expect($child->fresh()->father_id)->toBe(4)
        ->and(Person::find(10))->toBeNull()
        ->and(Person::withTrashed()->find(10)->merged_into_id)->toBe(4)
        ->and(AuditLog::where('action', 'person.merged')->where('subject_id', 10)->exists())->toBeTrue();
});

it('moves the duplicate marriages to the target', function () {
    $m = Marriage::create(['husband_id' => 10, 'wife_name' => 'زوجة المكرر', 'origin_type' => 'inside']);
    merge($this->admin, 10, 4)->assertOk();
    expect($m->fresh()->husband_id)->toBe(4);
});

it('repoints users linked to or scoped on the duplicate', function () {
    $sup = User::factory()->supervisor(10)->create(['linked_person_id' => 10]);
    merge($this->admin, 10, 4)->assertOk();
    expect($sup->fresh()->branch_root_person_id)->toBe(4)
        ->and($sup->fresh()->linked_person_id)->toBe(4);
});

it('reports the duplicate as deleted in the delta', function () {
    $v = $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/tree/snapshot')->json('version');
    merge($this->admin, 10, 4)->assertOk();
    $this->actingAs($this->admin, 'sanctum')->getJson("/api/v1/tree/changes?since={$v}")
        ->assertJsonPath('deleted.persons', [10]);
});

it('rejects merging a record into itself, unknown ids, or a descendant', function () {
    merge($this->admin, 4, 4)->assertStatus(422)->assertJsonPath('message', 'اختر سجلين مختلفين للدمج.');
    merge($this->admin, 99, 4)->assertStatus(404);
    merge($this->admin, 10, 99)->assertStatus(422)->assertJsonValidationErrors('target_id');
    merge($this->admin, 4, 7)->assertStatus(422)->assertJsonPath('message', 'لا يمكن الدمج في أحد أفراد ذرية السجل نفسه.');
});

it('is admin only', function () {
    merge(User::factory()->supervisor(4)->create(), 10, 4)
        ->assertStatus(403)->assertJsonPath('message', 'دمج التكرارات متاح للإدارة العليا فقط.');
});

it('re-points mother and wife links to the kept record', function () {
    $child = Person::create(['first_name' => 'ابن الأم', 'father_id' => 7, 'mother_id' => 10]);
    $m = Marriage::create(['husband_id' => 7, 'wife_id' => 10, 'wife_name' => 'الزوجة', 'origin_type' => 'inside']);

    merge($this->admin, 10, 4)->assertOk();
    expect($child->fresh()->mother_id)->toBe(4)
        ->and($m->fresh()->wife_id)->toBe(4);
});

