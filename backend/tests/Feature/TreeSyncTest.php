<?php

use App\Models\Person;
use App\Models\User;
use App\Services\TreeVersion;
use Database\Seeders\DevFamilySeeder;
use Illuminate\Support\Facades\DB;

beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->admin = User::factory()->admin()->create();
    $this->member = User::factory()->member()->create();
});

it('returns the whole tree with a version', function () {
    $res = $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/tree/snapshot')->assertOk();

    expect($res->json('persons'))->toHaveCount(10)
        ->and($res->json('marriages'))->toHaveCount(4)
        ->and($res->json('version'))->toBeInt()
        ->and($res->json('marriages.0'))->toHaveKeys(['id', 'husband_id', 'wife_name', 'origin_type', 'order', 'version']);
});

it('answers 304 when the client already has this version', function () {
    $etag = $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/tree/snapshot')->headers->get('ETag');

    $this->actingAs($this->admin, 'sanctum')
        ->getJson('/api/v1/tree/snapshot', ['If-None-Match' => $etag])
        ->assertStatus(304);
});

it('uses a different etag per privacy class', function () {
    $a = $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/tree/snapshot')->headers->get('ETag');
    $m = $this->actingAs($this->member, 'sanctum')->getJson('/api/v1/tree/snapshot')->headers->get('ETag');
    expect($a)->not->toBe($m);
});

it('lists only rows changed since a version', function () {
    $v = $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/tree/snapshot')->json('version');

    DB::transaction(function () {
        $p = Person::find(9);
        $p->current_place = 'مصراتة';
        app(TreeVersion::class)->touch($p);
        $p->save();
    });

    $res = $this->actingAs($this->admin, 'sanctum')->getJson("/api/v1/tree/changes?since={$v}")->assertOk();
    expect(collect($res->json('persons'))->pluck('id')->all())->toBe([9])
        ->and($res->json('version'))->toBeGreaterThan($v)
        ->and($res->json('deleted.persons'))->toBe([]);
});

it('reports soft-deleted persons as deleted', function () {
    $v = $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/tree/snapshot')->json('version');

    DB::transaction(function () {
        $p = Person::find(10);
        app(TreeVersion::class)->touch($p);
        $p->save();
        $p->delete();
    });

    $res = $this->actingAs($this->admin, 'sanctum')->getJson("/api/v1/tree/changes?since={$v}");
    expect($res->json('deleted.persons'))->toBe([10])
        ->and($res->json('persons'))->toBe([]);
});

it('returns 410 for a version from the future', function () {
    $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/tree/changes?since=999999')->assertStatus(410);
});

it('hides living current places in a member snapshot', function () {
    $persons = collect($this->actingAs($this->member, 'sanctum')->getJson('/api/v1/tree/snapshot')->json('persons'));
    expect($persons->firstWhere('id', 6)['current_place'])->toBeNull()
        ->and($persons->firstWhere('id', 4)['current_place'])->toBe('البيضاء');
});

it('requires auth', function () {
    $this->getJson('/api/v1/tree/snapshot')->assertStatus(401);
});
