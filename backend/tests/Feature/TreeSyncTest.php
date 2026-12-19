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
        ->and($res->json('marriages.0'))->toHaveKeys(['id', 'husband_id', 'wife_id', 'wife_name', 'wife_info', 'origin_type', 'order', 'version']);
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

/*
 * The device keeps the snapshot row as the person's record and the Prophet's
 * chart reads the biography (his foster brothers), the places and the source
 * from it. A row that left them out silently emptied those screens. Every
 * field of the card belongs in the row, except the ones below, which are
 * private or only make sense on the card itself. A new card field has to be
 * added to PersonLiteResource or deliberately listed here.
 */
const CARD_ONLY_FIELDS = ['phone', 'national_id', 'narration', 'images', 'masked', 'created_at', 'updated_at', 'can'];

it('carries every non-private field of the card in the snapshot row', function () {
    $this->actingAs($this->admin, 'sanctum');
    $rows = collect($this->getJson('/api/v1/tree/snapshot')->json('persons'))->keyBy('id');

    $differ = [];
    foreach ($rows as $id => $row) {
        $card = $this->getJson("/api/v1/persons/{$id}")->assertOk()->json();
        foreach (collect($card)->except(CARD_ONLY_FIELDS) as $field => $value) {
            if (! array_key_exists($field, $row) || $row[$field] !== $value) {
                $differ["person {$id}"][] = $field;
            }
        }
    }
    expect($differ)->toBe([]);
    expect($rows->get(4)['bio'])->toBeString()->not->toBe('')
        ->and($rows->get(4)['birth_place'])->not->toBeNull()
        ->and($rows->get(4)['burial_place'])->not->toBeNull()
        ->and($rows->get(4)['verification_source'])->not->toBeNull();
});

it('never carries phone or national id in the snapshot, the delta or search', function () {
    foreach ([$this->admin, $this->member] as $user) {
        $this->actingAs($user, 'sanctum');
        $rows = array_merge(
            $this->getJson('/api/v1/tree/snapshot')->json('persons'),
            $this->getJson('/api/v1/tree/changes?since=0')->json('persons'),
            $this->getJson('/api/v1/persons/search?q='.urlencode('عبد'))->json('data') ?? [],
        );
        expect($rows)->not->toBeEmpty();
        foreach ($rows as $row) {
            expect($row)->not->toHaveKey('phone')->not->toHaveKey('national_id');
        }
    }
});

it('sends the full text in the delta too', function () {
    $v = $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/tree/snapshot')->json('version');

    DB::transaction(function () {
        $p = Person::find(9);
        $p->bio = 'نبذة جديدة عن خالد.';
        $p->birth_place = 'درنة';
        $p->burial_place = 'بنغازي';
        $p->verification_source = 'وثيقة عائلية';
        app(TreeVersion::class)->touch($p);
        $p->save();
    });

    $row = collect($this->actingAs($this->admin, 'sanctum')->getJson("/api/v1/tree/changes?since={$v}")->json('persons'))->firstWhere('id', 9);
    expect($row)->toMatchArray([
        'bio' => 'نبذة جديدة عن خالد.',
        'birth_place' => 'درنة',
        'burial_place' => 'بنغازي',
        'verification_source' => 'وثيقة عائلية',
    ]);
});
