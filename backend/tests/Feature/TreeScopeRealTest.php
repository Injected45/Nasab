<?php

use App\Models\User;
use App\Services\FamilyImporter;
use App\Services\TreeScope;

/*
 * Owner, 2026-12-21, on the real tree: «المهدي عبدالله محمد بوفراج … صعوداً
 * إلى برعاص ومنها إلى رسول الله ﷺ إلى كعب». المهدي (219) up to كعب (77) sees
 * the line the app draws, through فاطمة (29), the Prophet ﷺ (4) and his
 * father عبدالله (3), beside the fathers' line through علي (33) and أبو طالب
 * (8) that counts the generations. Up to أبوفراج (152) he sees neither.
 */
beforeEach(function () {
    app(FamilyImporter::class)->import(json_decode(file_get_contents(database_path('data/prophet_family.json')), true));
});

function mahdiUpTo(int $ceiling, ?int $branch = null): User
{
    return User::factory()->create([
        'role' => 'member',
        'linked_person_id' => 219,
        'branch_root_person_id' => 219,
        'view_scope' => 'line',
        'view_root_person_id' => $ceiling,
        'view_branch_person_id' => $branch,
    ]);
}

it('takes his line through the Prophet ﷺ when it reaches above him', function () {
    $scope = app(TreeScope::class)->for(mahdiUpTo(77));
    foreach ([219, 205, 152, 66, 34, 29, 4, 3, 33, 8, 2, 77] as $id) {
        expect($scope->hasPerson($id))->toBeTrue("$id");
    }
    expect($scope->hasMarriage(115))->toBeTrue('علي and فاطمة: his line comes through it')
        ->and($scope->hasMarriage(103))->toBeTrue('the Prophet ﷺ and خديجة, mother of فاطمة')
        ->and($scope->hasMarriage(104))->toBeFalse('another wife of the Prophet ﷺ')
        ->and($scope->hasPerson(217))->toBeFalse('his brother')
        ->and($scope->hasPerson(30))->toBeFalse('another child of the Prophet ﷺ')
        ->and($scope->topDepth)->toBe(0)
        ->and($scope->throughKaab)->toBeTrue();
});

it('takes neither route above a ceiling below them', function () {
    $scope = app(TreeScope::class)->for(mahdiUpTo(152));
    foreach ([4, 29, 33, 66] as $id) {
        expect($scope->hasPerson($id))->toBeFalse("$id");
    }
    expect(array_keys($scope->persons))->toEqualCanonicalizing([219, 205, 196, 152]);
});

it('stops at علي when he is the ceiling: the Prophet ﷺ is not under him', function () {
    $scope = app(TreeScope::class)->for(mahdiUpTo(33));
    expect($scope->hasPerson(33))->toBeTrue()
        ->and($scope->hasPerson(29))->toBeFalse()
        ->and($scope->hasPerson(4))->toBeFalse();
});

it('offers the ceiling along the fathers only: فاطمة and the Prophet ﷺ are refused, عبدالمطلب shows him', function () {
    $admin = User::factory()->admin()->create();
    $post = fn (int $ceiling, string $phone) => $this->actingAs($admin, 'sanctum')->postJson('/api/v1/users', [
        'name' => 'المهدي', 'phone' => $phone, 'role' => 'member', 'linked_person_id' => 219,
        'view_scope' => 'line', 'view_root_person_id' => $ceiling,
    ]);
    foreach ([29, 4] as $ceiling) {
        $post($ceiling, '+218911114444')->assertStatus(422)
            ->assertJsonPath('errors.view_root_person_id.0', 'هذا الاسم ليس من أجداده.');
    }
    $id = $post(2, '+218911114445')->assertCreated()->json('id');
    expect(app(TreeScope::class)->for(User::find($id))->hasPerson(4))->toBeTrue('the Prophet ﷺ, under عبدالمطلب');
});

// Owner, 2026-12-22, step by step: his father's branch opens his brothers
// (يعقوب 217 among them), أبوفراج's his father's uncles (علي 197); nothing
// beside his line (مسعود 120, a son of محمد 66) while the ceiling is above.
it('opens his brothers, then the branches of أبوفراج, and nothing beside them', function () {
    $scope = app(TreeScope::class)->for(mahdiUpTo(66, 205));
    expect($scope->hasPerson(217))->toBeTrue('his brother')
        ->and($scope->hasPerson(306))->toBeTrue('another brother')
        ->and($scope->hasPerson(197))->toBeFalse('a brother of his grandfather')
        ->and($scope->topId)->toBe(66);

    $scope = app(TreeScope::class)->for(mahdiUpTo(66, 152));
    foreach ([217, 197, 199, 193] as $id) {
        expect($scope->hasPerson($id))->toBeTrue("$id");
    }
    expect($scope->hasPerson(120))->toBeFalse('a son of محمد (66), beside his line')
        ->and($scope->hasPerson(119))->toBeTrue('حسين, of his line')
        ->and($scope->hasPerson(66))->toBeTrue('the ceiling');
});

// What the server sends is what the users form counts (scoped_view_test pins
// the same 52 with seenPart), and no row links outside it.
it('sends 52 names up to محمد (66) with the branches of أبوفراج, every link inside', function () {
    $snap = $this->actingAs(mahdiUpTo(66, 152), 'sanctum')->getJson('/api/v1/tree/snapshot')->assertOk();
    $persons = collect($snap->json('persons'));
    $ids = $persons->pluck('id')->all();
    $marriages = collect($snap->json('marriages'))->pluck('id')->all();
    expect($ids)->toHaveCount(52);
    foreach ($persons as $p) {
        foreach (['father_id', 'mother_id'] as $link) {
            if ($p[$link] !== null) {
                expect($ids)->toContain($p[$link]);
            }
        }
        if ($p['marriage_id'] !== null) {
            expect($marriages)->toContain($p['marriage_id']);
        }
    }
});

// Owner, 2026-12-26: the app draws a deceased person with no children in red.
// خديجة (195), a daughter of أبوفراج, has hers by a husband outside the part:
// her id says so, and none of theirs is sent.
it('names the daughters whose children are outside his part, by id alone', function () {
    $scope = app(TreeScope::class)->for(mahdiUpTo(66, 152));
    expect($scope->mothersElsewhere)->toContain(195)->not->toContain(193);
    foreach ($scope->mothersElsewhere as $id) {
        expect($scope->hasPerson($id))->toBeTrue("$id");
    }
    $this->actingAs(mahdiUpTo(66, 152), 'sanctum')->getJson('/api/v1/tree/snapshot')
        ->assertOk()->assertJsonPath('scope.mothers_elsewhere', $scope->mothersElsewhere);
});
