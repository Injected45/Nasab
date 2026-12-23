<?php

use App\Models\AuditLog;
use App\Models\ChangeRequest;
use App\Models\Marriage;
use App\Models\Person;
use App\Models\User;
use App\Services\TreeVersion;
use Database\Seeders\DevFamilySeeder;

beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->admin = User::factory()->admin()->create();
    $this->supervisor = User::factory()->supervisor(4)->create();
    $this->member = User::factory()->member()->create();
});

$draft = ['first_name' => 'يوسف', 'father_id' => 7, 'birth_year' => 2020];

it('creates directly for an admin with a server id', function () use ($draft) {
    $before = app(TreeVersion::class)->current();
    $res = $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons', $draft)->assertCreated();

    $id = $res->json('id');
    expect($id)->toBeGreaterThan(10)
        ->and(Person::find($id)->created_by)->toBe($this->admin->id)
        ->and(Person::find($id)->tree_version)->toBeGreaterThan($before)
        ->and(AuditLog::where('action', 'person.created')->where('subject_id', $id)->exists())->toBeTrue();
});

it('queues a member addition as a change request', function () use ($draft) {
    $this->actingAs($this->member, 'sanctum')->postJson('/api/v1/persons', $draft)
        ->assertStatus(202)
        ->assertJsonPath('change_request.status', 'pending')
        ->assertJsonPath('message', 'تم إرسال الطلب إلى قائمة الاعتماد المركزي.');

    expect(Person::count())->toBe(10)
        ->and(ChangeRequest::first()->payload['first_name'])->toBe('يوسف');
});

it('refuses a supervisor adding outside the branch', function () use ($draft) {
    $this->actingAs($this->supervisor, 'sanctum')->postJson('/api/v1/persons', [...$draft, 'father_id' => 9])
        ->assertStatus(403)
        ->assertJsonPath('message', 'خارج نطاق الفرع المخصص لك (فرع سالم فقط).');
});

it('validates in Arabic', function () {
    // A parent is required except for the super admin (a line's first ancestor).
    $this->actingAs($this->supervisor, 'sanctum')->postJson('/api/v1/persons', ['first_name' => ' '])
        ->assertStatus(422)
        ->assertJsonPath('errors.first_name.0', 'يرجى إدخال الاسم الأول.')
        ->assertJsonPath('errors.father_id.0', 'يرجى اختيار الأب في السلسلة.');

    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons', ['first_name' => 'أ', 'father_id' => 7, 'birth_year' => 3000])
        ->assertStatus(422)->assertJsonPath('errors.birth_year.0', 'السنة في المستقبل');

    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons', ['first_name' => 'أ', 'father_id' => 7, 'is_alive' => false, 'birth_year' => 1990, 'death_year' => 1980])
        ->assertStatus(422)->assertJsonPath('errors.death_year.0', 'سنة الوفاة قبل سنة الميلاد.');
});

it('rejects a marriage that belongs to another father', function () {
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons', ['first_name' => 'أ', 'father_id' => 7, 'marriage_id' => 101])
        ->assertStatus(422)->assertJsonValidationErrors('marriage_id');
});

it('lets only the super admin lock a record', function () {
    $this->actingAs($this->supervisor, 'sanctum')->postJson('/api/v1/persons', ['first_name' => 'أ', 'father_id' => 7, 'is_locked' => true])
        ->assertStatus(422)->assertJsonValidationErrors('is_locked');
});

it('updates directly and bumps the row version', function () {
    $this->actingAs($this->admin, 'sanctum')->putJson('/api/v1/persons/9', ['current_place' => 'مصراتة', 'version' => 1])
        ->assertOk()->assertJsonPath('current_place', 'مصراتة')->assertJsonPath('version', 2);
});

it('answers 409 to a stale version', function () {
    $this->actingAs($this->admin, 'sanctum')->putJson('/api/v1/persons/9', ['bio' => 'أ', 'version' => 1])->assertOk();
    $this->actingAs($this->admin, 'sanctum')->putJson('/api/v1/persons/9', ['bio' => 'ب', 'version' => 1])
        ->assertStatus(409)
        ->assertJsonPath('message', 'تم تعديل هذا السجل من مستخدم آخر، حدّث الصفحة.');
});

it('refuses an edit that creates a cycle', function () {
    $this->actingAs($this->admin, 'sanctum')->putJson('/api/v1/persons/4', ['father_id' => 7, 'version' => 1])
        ->assertStatus(422)
        ->assertJsonPath('errors.father_id.0', 'لا يمكن جعل أحد الذرية أباً لجده.');
});

it('refuses a supervisor moving a person out of the branch', function () {
    $this->actingAs($this->supervisor, 'sanctum')->putJson('/api/v1/persons/7', ['father_id' => 9, 'version' => 1])
        ->assertStatus(403);
});

it('queues a member edit with the base version', function () {
    $this->actingAs($this->member, 'sanctum')->putJson('/api/v1/persons/9', ['current_place' => 'مصراتة', 'version' => 1])
        ->assertStatus(202)
        ->assertJsonPath('message', 'تم إرسال التعديل إلى قائمة الاعتماد المركزي.');

    expect(Person::find(9)->current_place)->toBe('طرابلس')
        ->and(ChangeRequest::first()->base_version)->toBe(1)
        ->and(ChangeRequest::first()->person_id)->toBe(9);
});

it('clears death fields when marked alive', function () {
    $this->actingAs($this->admin, 'sanctum')->putJson('/api/v1/persons/4', ['is_alive' => true, 'version' => 1])
        ->assertOk()->assertJsonPath('death_year', null)->assertJsonPath('burial_place', null);
});

it('creates a marriage for a father with the next order', function () {
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons/3/marriages', ['wife_name' => 'البطن الثالث', 'origin_type' => 'outside'])
        ->assertCreated()->assertJsonPath('order', 3)->assertJsonPath('husband_id', 3);
});

it('sends a member\'s marriage for approval instead of adding it', function () {
    $this->actingAs($this->member, 'sanctum')->postJson('/api/v1/persons/9/marriages', ['wife_name' => 'أ', 'origin_type' => 'inside'])
        ->assertStatus(202);
    expect(Marriage::where('husband_id', 9)->count())->toBe(0)
        ->and(ChangeRequest::where('type', 'wife_add')->where('person_id', 9)->exists())->toBeTrue();
});

it('moves a child to another wife of his father, and nobody under him is touched', function () {
    $father = Person::create(['first_name' => 'أب']);
    $old = Marriage::create(['husband_id' => $father->id, 'wife_name' => 'الأولى', 'origin_type' => 'outside', 'order' => 1]);
    $new = Marriage::create(['husband_id' => $father->id, 'wife_name' => 'فاطمة', 'origin_type' => 'outside', 'order' => 2]);
    $child = Person::create(['first_name' => 'محمد', 'father_id' => $father->id])->fresh();
    $own = Marriage::create(['husband_id' => $child->id, 'wife_name' => 'زوجته', 'origin_type' => 'outside', 'order' => 1]);
    $grandchild = Person::create(['first_name' => 'سالم', 'father_id' => $child->id, 'marriage_id' => $own->id])->fresh();
    $before = [$grandchild->getAttributes(), $own->fresh()->getAttributes()];

    // from no mother to the first, then to the second
    foreach ([$old, $new] as $i => $marriage) {
        $this->actingAs($this->admin, 'sanctum')
            ->putJson("/api/v1/persons/{$child->id}", ['marriage_id' => $marriage->id, 'version' => $i + 1])
            ->assertOk();
        expect($child->fresh()->only(['father_id', 'marriage_id']))->toBe(['father_id' => $father->id, 'marriage_id' => $marriage->id]);
    }

    expect([$grandchild->fresh()->getAttributes(), $own->fresh()->getAttributes()])->toBe($before);

    $this->actingAs($this->admin, 'sanctum')
        ->putJson("/api/v1/persons/{$child->id}", ['marriage_id' => $own->id, 'version' => 3])
        ->assertStatus(422)->assertJsonValidationErrors('marriage_id');
    expect($child->fresh()->marriage_id)->toBe($new->id);
});
