<?php

use App\Models\Marriage;
use App\Models\Person;
use App\Models\User;
use Database\Seeders\DevFamilySeeder;

beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->admin = User::factory()->admin()->create();
    // A woman of the family: daughter of مختار (5), so a cousin line to سالم's (4).
    $this->wife = Person::create(['first_name' => 'مريم', 'gender' => 'female', 'father_id' => 5]);
});

it('links a wife from inside the family to her own record', function () {
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons/7/marriages', [
        'wife_name' => 'مريم بنت مختار', 'origin_type' => 'inside', 'wife_id' => $this->wife->id,
    ])->assertCreated()->assertJsonPath('wife_id', $this->wife->id);
});

it('refuses a wife linked to a man of her own line', function () {
    // 8 is her brother (same father), 5 her father, 9 her nephew.
    foreach ([8, 5, 3] as $husband) {
        $this->actingAs($this->admin, 'sanctum')->postJson("/api/v1/persons/{$husband}/marriages", [
            'wife_name' => 'مريم', 'origin_type' => 'inside', 'wife_id' => $this->wife->id,
        ])->assertStatus(422)->assertJsonValidationErrors('wife_id');
    }
});

it('refuses a wife that is not a woman, an outside origin, or a second link to the same husband', function () {
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons/7/marriages', [
        'wife_name' => 'ذكر', 'origin_type' => 'inside', 'wife_id' => 9,
    ])->assertStatus(422)->assertJsonValidationErrors('wife_id');
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons/7/marriages', [
        'wife_name' => 'مريم', 'origin_type' => 'outside', 'wife_id' => $this->wife->id,
    ])->assertStatus(422)->assertJsonValidationErrors('wife_id');

    $link = ['wife_name' => 'مريم', 'origin_type' => 'inside', 'wife_id' => $this->wife->id];
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons/7/marriages', $link)->assertCreated();
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons/7/marriages', $link)
        ->assertStatus(422)->assertJsonValidationErrors('wife_id');
});

it('links a wife from outside the family only to a standalone record of her own', function () {
    // her own record outside every line: allowed (she can then carry her own status)
    $outsider = Person::create(['first_name' => 'رابحة عيسى معيوف', 'gender' => 'female']);
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons/7/marriages', [
        'wife_name' => 'رابحة عيسى معيوف', 'origin_type' => 'outside', 'wife_id' => $outsider->id,
    ])->assertCreated()->assertJsonPath('wife_id', $outsider->id);

    // a woman of the family (she has a father, or a mother, in the tree): still refused
    $daughter = Person::create(['first_name' => 'بنت', 'gender' => 'female', 'mother_id' => $outsider->id]);
    foreach ([$this->wife->id, $daughter->id] as $id) {
        $m = Marriage::create(['husband_id' => 8, 'wife_name' => 'خارجية', 'origin_type' => 'outside', 'order' => 9]);
        $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/marriages/{$m->id}", ['version' => 1, 'wife_id' => $id])
            ->assertStatus(422)->assertJsonValidationErrors('wife_id');
    }
});

it('links an existing batn to the wife and bumps its version', function () {
    $m = Marriage::create(['husband_id' => 7, 'wife_name' => 'مريم بنت مختار', 'origin_type' => 'inside', 'order' => 1]);
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/marriages/{$m->id}", ['version' => 1, 'wife_id' => $this->wife->id])
        ->assertOk()->assertJsonPath('wife_id', $this->wife->id)->assertJsonPath('version', 2);
    // a stale version is refused
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/marriages/{$m->id}", ['version' => 1, 'wife_id' => null])
        ->assertStatus(409);
});

it('never records a child again under a linked wife alone', function () {
    Marriage::create(['husband_id' => 7, 'wife_name' => 'مريم', 'wife_id' => $this->wife->id, 'origin_type' => 'inside', 'order' => 1]);
    // under the mother alone: refused, with the reason in Arabic
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons', ['first_name' => 'ابن', 'mother_id' => $this->wife->id])
        ->assertStatus(422)->assertJsonValidationErrors('mother_id');
    // under the father (his batn) is the way, and she then shows it through the link
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons', ['first_name' => 'ابن', 'father_id' => 7])
        ->assertCreated();
});
