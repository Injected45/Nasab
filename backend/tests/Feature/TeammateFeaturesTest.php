<?php

use App\Models\Marriage;
use App\Models\Person;
use App\Models\User;
use App\Services\LineageService;
use Database\Seeders\DevFamilySeeder;

/*
 * Server support for the app features from main (builds 3-7): national
 * number, stages, children recorded under their mother, adding a father
 * above a root, deleting a branch.
 */
beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->admin = User::factory()->admin()->create();
    $this->supervisor = User::factory()->supervisor(4)->create();
    $this->member = User::factory()->member()->create();
});

it('stores the national number and masks it like the phone', function () {
    $this->actingAs($this->admin, 'sanctum')->putJson('/api/v1/persons/6', ['national_id' => '119900123456', 'version' => 1])
        ->assertOk()->assertJsonPath('national_id', '119900123456');

    $this->actingAs($this->member, 'sanctum')->getJson('/api/v1/persons/6')
        ->assertJsonPath('national_id', null)
        ->assertJsonPath('masked', ['phone', 'national_id', 'current_place']);
    expect($this->actingAs($this->member, 'sanctum')->getJson('/api/v1/tree/snapshot')->getContent())
        ->not->toContain('119900123456');
});

it('accepts digits only for the national number', function () {
    $this->actingAs($this->admin, 'sanctum')->putJson('/api/v1/persons/6', ['national_id' => '12AB', 'version' => 1])
        ->assertStatus(422)->assertJsonValidationErrors('national_id');
});

it('stores the documentation stage (1-5)', function () {
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons', ['first_name' => 'أ', 'father_id' => 7, 'stage' => 2])
        ->assertCreated()->assertJsonPath('stage', 2);
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons', ['first_name' => 'ب', 'father_id' => 7, 'stage' => 9])
        ->assertStatus(422)->assertJsonValidationErrors('stage');
});

it('records a child under his mother when no father is given', function () {
    $mother = Person::create(['first_name' => 'مريم', 'gender' => 'female', 'father_id' => 6]);
    $id = $this->actingAs($this->supervisor, 'sanctum')
        ->postJson('/api/v1/persons', ['first_name' => 'عيسى', 'mother_id' => $mother->id])
        ->assertCreated()->assertJsonPath('mother_id', $mother->id)->json('id');

    // Lineage (and so the supervisor's branch) runs through the mother.
    expect(app(LineageService::class)->ancestorIds($id))->toBe([$id, $mother->id, 6, 4, 3, 2, 1]);
});

it('requires fathers to be men and mothers to be women', function () {
    $woman = Person::create(['first_name' => 'مريم', 'gender' => 'female', 'father_id' => 6]);
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons', ['first_name' => 'أ', 'father_id' => $woman->id])
        ->assertStatus(422)->assertJsonValidationErrors('father_id');
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons', ['first_name' => 'أ', 'mother_id' => 7])
        ->assertStatus(422)->assertJsonValidationErrors('mother_id');
});

it('lets only the super admin add a person with no parent', function () {
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons', ['first_name' => 'جد أول'])
        ->assertCreated()->assertJsonPath('father_id', null);
    $this->actingAs($this->supervisor, 'sanctum')->postJson('/api/v1/persons', ['first_name' => 'جد أول'])
        ->assertStatus(422)->assertJsonPath('errors.father_id.0', 'يرجى اختيار الأب في السلسلة.');
});

it('adds a father above a root person (super admin)', function () {
    $res = $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons/1/father', ['first_name' => 'الأصل', 'nickname' => 'المجهول'])
        ->assertCreated()
        ->assertJsonPath('first_name', 'الأصل')
        ->assertJsonPath('is_alive', false)
        ->assertJsonPath('message', 'تمت إضافة الأصل أبًا لـ آدم.');
    expect(Person::find(1)->father_id)->toBe($res->json('id'));
});

it('refuses adding a father when there is one, or to non-admins', function () {
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons/7/father', ['first_name' => 'س'])
        ->assertStatus(422)->assertJsonPath('message', 'لهذا الاسم أب مسجل بالفعل.');
    $this->actingAs($this->supervisor, 'sanctum')->postJson('/api/v1/persons/1/father', ['first_name' => 'س'])
        ->assertStatus(403)->assertJsonPath('message', 'إضافة الأب الأعلى من صلاحية المشرف العام فقط.');
});

it('deletes a person with the whole branch and reports it in the delta', function () {
    $v = $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/tree/snapshot')->json('version');
    $wife = Marriage::create(['husband_id' => 6, 'wife_id' => 9, 'wife_name' => 'ز', 'origin_type' => 'inside']);

    $this->actingAs($this->admin, 'sanctum')->deleteJson('/api/v1/persons/5') // مختار → إبراهيم → خالد
        ->assertOk()->assertJsonPath('message', 'تم حذف الاسم وذريته (3) وكل بياناتهم.');

    expect(Person::find(5))->toBeNull()->and(Person::find(9))->toBeNull()
        ->and(Person::withTrashed()->find(9))->not->toBeNull()   // history kept
        ->and($wife->fresh()->wife_id)->toBeNull();              // link to a deleted wife dropped
    $deleted = $this->actingAs($this->admin, 'sanctum')->getJson("/api/v1/tree/changes?since={$v}")->json('deleted.persons');
    expect($deleted)->toEqualCanonicalizing([5, 8, 9]);
});

it('never deletes someone added since the user saw the branch', function () {
    $this->actingAs($this->admin, 'sanctum');
    // Decided offline over 5, 8 and 9; meanwhile a son was added to 9.
    $son = $this->postJson('/api/v1/persons', ['first_name' => 'يوسف', 'father_id' => 9])->json('id');
    $this->deleteJson('/api/v1/persons/5', ['known' => [5, 8, 9]])->assertStatus(409);
    expect(Person::query()->whereIn('id', [5, 8, 9, $son])->count())->toBe(4);

    // Someone who left the branch since is no reason to stop.
    $this->deleteJson('/api/v1/persons/5', ['known' => [5, 8, 9, $son, 999]])->assertOk()->assertJsonPath('deleted', 4);
});

it('lets only the super admin delete', function () {
    $this->actingAs($this->supervisor, 'sanctum')->deleteJson('/api/v1/persons/7')
        ->assertStatus(403)->assertJsonPath('message', 'حذف الأسماء من صلاحية المشرف العام فقط.');
});
