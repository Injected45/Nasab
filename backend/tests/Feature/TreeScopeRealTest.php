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

function mahdiUpTo(int $ceiling): User
{
    return User::factory()->create([
        'role' => 'member',
        'linked_person_id' => 219,
        'branch_root_person_id' => 219,
        'view_scope' => 'line',
        'view_root_person_id' => $ceiling,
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
