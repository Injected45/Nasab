<?php

use App\Models\Document;
use App\Models\Marriage;
use App\Models\Person;
use App\Models\PersonImage;
use App\Models\User;
use App\Services\TreeScope;
use Database\Seeders\DevFamilySeeder;
use Illuminate\Support\Facades\Route;
use Illuminate\Support\Facades\Storage;

/*
 * Owner, 2026-12-21: an account sees its own line up to a chosen ancestor and
 * its own descendants, and nothing beside them. The fixture:
 *   1 آدم → 2 عدنان → 3 برعاص → 4 سالم → 6 عبدالله → 7 المهدي
 *                              → 5 مختار → 8 إبراهيم → 9 خالد
 *                              → 10 سالم (مكرر للفحص)
 * An account of عبدالله (6) up to برعاص (3) sees 3, 4, 6, 7.
 */
beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    Storage::fake('narrations');
    $this->admin = User::factory()->admin()->create();
    $this->viewer = scoped('viewer', 6, 3);
});

/** An account of person $linked that sees up to $ceiling, and the whole offspring of $branch. */
function scoped(string $role, int $linked, ?int $ceiling, ?int $branch = null): User
{
    return User::factory()->create([
        'role' => $role,
        'linked_person_id' => $linked,
        'branch_root_person_id' => $role === 'viewer' ? null : $linked,
        'view_scope' => $ceiling === null ? 'all' : 'line',
        'view_root_person_id' => $ceiling,
        'view_branch_person_id' => $branch,
    ]);
}

/** Words found only in the records he may not see (names, places, wives). */
const HIDDEN = ['آدم', 'عدنان', 'مختار', 'إبراهيم', 'خالد', 'مكرر', 'طرابلس', 'بنغازي'];

function ids(array $rows): array
{
    return collect($rows)->pluck('id')->sort()->values()->all();
}

it('sees his line up to the ceiling and his descendants, nothing beside them', function () {
    $snap = $this->actingAs($this->viewer, 'sanctum')->getJson('/api/v1/tree/snapshot')->assertOk();

    expect(ids($snap->json('persons')))->toBe([3, 4, 6, 7])
        // His own marriages, and of an ancestor only the one his line comes through.
        ->and(ids($snap->json('marriages')))->toBe([101, 103])
        ->and($snap->json('scope.top_id'))->toBe(3)
        ->and($snap->json('scope.top_depth'))->toBe(2)
        ->and($snap->json('scope.above'))->toBe([2, 1])
        ->and($snap->json('scope.through_kaab'))->toBeFalse();
    // The ceiling stands first in the line: no link to the father he cannot see.
    $top = collect($snap->json('persons'))->firstWhere('id', 3);
    expect($top['father_id'])->toBeNull();
    foreach (HIDDEN as $word) {
        expect(readable($snap->getContent()))->not->toContain($word);
    }
});

it('sends the whole tree to a super admin and to an account that sees it all', function () {
    $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/tree/snapshot')
        ->assertOk()->assertJsonCount(10, 'persons')->assertJsonPath('scope', null);
    $this->actingAs(scoped('member', 6, null), 'sanctum')->getJson('/api/v1/tree/snapshot')
        ->assertOk()->assertJsonCount(10, 'persons');
});

// Owner, 2026-12-22: «يسمح له برؤية إخوته وفروعهم … أعمامه وفروعهم وهكذا».
it('opens his brothers, then his uncles, with their branches, up to the ceiling and no further', function () {
    $admin = fn () => $this->actingAs($this->admin, 'sanctum');
    // A half-brother of عبدالله (6): سالم (4) by a second wife, and his son.
    $second = $admin()->postJson('/api/v1/persons/4/marriages', ['wife_name' => 'زوجة ثانية', 'origin_type' => 'outside'])->assertCreated()->json('id');
    $brother = $admin()->postJson('/api/v1/persons', ['first_name' => 'حمد', 'gender' => 'male', 'father_id' => 4, 'marriage_id' => $second])->assertCreated()->json('id');
    $nephew = $admin()->postJson('/api/v1/persons', ['first_name' => 'راشد', 'gender' => 'male', 'father_id' => $brother])->assertCreated()->json('id');
    $seen = fn (?int $branch, int $ceiling = 3) => $this->actingAs(scoped('viewer', 6, $ceiling, $branch), 'sanctum')->getJson('/api/v1/tree/snapshot')->assertOk();

    // His own, as before.
    expect(ids($seen(null)->json('persons')))->toBe([3, 4, 6, 7]);

    // His father's: his brother and his brother's son, the brother with his mother.
    $snap = $seen(4);
    expect(ids($snap->json('persons')))->toBe([3, 4, 6, 7, $brother, $nephew])
        ->and(ids($snap->json('marriages')))->toBe([101, 103, $second])
        ->and(collect($snap->json('persons'))->firstWhere('id', $brother)['marriage_id'])->toBe($second)
        ->and($snap->json('scope.top_id'))->toBe(3);
    foreach (HIDDEN as $word) {
        expect(readable($snap->getContent()))->not->toContain($word);
    }

    // His grandfather's (the ceiling here): his uncles and their branches too.
    $snap = $seen(3);
    expect(ids($snap->json('persons')))->toBe([3, 4, 5, 6, 7, 8, 9, 10, $brother, $nephew])
        ->and(ids($snap->json('marriages')))->toBe([101, 102, 103, 104, $second])
        ->and(readable($snap->getContent()))->not->toContain('عدنان');

    // One beside his line, or above the ceiling, leaves him his own: never more.
    expect(ids($seen(5)->json('persons')))->toBe([3, 4, 6, 7])
        ->and(ids($seen(3, 4)->json('persons')))->toBe([4, 6, 7]);
});

// Seeing wider gives no more to add to: he adds in his own branch alone.
it('adds in his own branch only, however wide he sees', function () {
    $supervisor = scoped('branch_supervisor', 6, 3, 3);
    $member = scoped('member', 6, 3, 3);
    $child = fn (int $father) => ['first_name' => 'ولد', 'gender' => 'male', 'father_id' => $father];

    $this->actingAs($supervisor, 'sanctum')->getJson('/api/v1/persons/8')->assertOk()
        ->assertJsonPath('can.update', false)->assertJsonPath('can.add_child', false);
    $this->actingAs($supervisor, 'sanctum')->postJson('/api/v1/persons', $child(8))->assertStatus(403);
    $this->actingAs($member, 'sanctum')->postJson('/api/v1/persons', $child(8))->assertStatus(403);
    $this->actingAs($supervisor, 'sanctum')->putJson('/api/v1/persons/8', ['bio' => 'x', 'version' => 1])->assertStatus(403);
    $this->actingAs($supervisor, 'sanctum')->postJson('/api/v1/persons', $child(7))->assertCreated();
});

it('sees nothing when his person or his ceiling is gone, never everything', function () {
    Person::find(7)->delete();
    $alone = scoped('viewer', 7, 3);
    $this->actingAs($alone, 'sanctum')->getJson('/api/v1/tree/snapshot')->assertOk()->assertJsonCount(0, 'persons');

    // A ceiling no longer above him leaves him alone with his descendants.
    $moved = scoped('viewer', 6, 5);
    expect(ids($this->actingAs($moved, 'sanctum')->getJson('/api/v1/tree/snapshot')->json('persons')))->toBe([6]);

    $none = User::factory()->create(['role' => 'viewer', 'view_scope' => 'line']);
    expect(app(TreeScope::class)->for($none)->persons)->toBe([]);
});

it('counts generations from كعب above a hidden ceiling', function () {
    $add = fn (string $name, int $father) => Person::find($this->actingAs($this->admin, 'sanctum')
        ->postJson('/api/v1/persons', ['first_name' => $name, 'gender' => 'male', 'father_id' => $father])->assertCreated()->json('id'));
    $luay = $add('لؤي', 2);
    $kaab = $add('كعب', $luay->id);
    $murra = $add('مرة', $kaab->id);
    $kilab = $add('كلاب', $murra->id);

    $scope = app(TreeScope::class)->for(scoped('viewer', $kilab->id, $murra->id));
    expect($scope->topDepth)->toBe(1)->and($scope->above)->toBe([$kaab->id])->and($scope->throughKaab)->toBeTrue();
    $scope = app(TreeScope::class)->for(scoped('viewer', $kilab->id, $kaab->id));
    expect($scope->topDepth)->toBe(0)->and($scope->above)->toBe([])->and($scope->throughKaab)->toBeTrue();
});

it('answers 410 when someone enters or leaves his part, and a plain delta otherwise', function () {
    $as = fn () => $this->actingAs($this->viewer, 'sanctum');
    $snap = $as()->getJson('/api/v1/tree/snapshot')->json();
    // By reference: each delta is asked for the part read last.
    $delta = function () use ($as, &$snap) {
        return $as()->getJson('/api/v1/tree/changes?since='.$snap['version'].'&scope='.$snap['scope']['hash']);
    };

    $delta()->assertOk()->assertJsonCount(0, 'persons');
    // An app that does not say which part it holds reads the snapshot again.
    $as()->getJson('/api/v1/tree/changes?since='.$snap['version'])->assertStatus(410);

    // A change inside his part comes as a delta; one beside it as gone.
    $this->actingAs($this->admin, 'sanctum')->putJson('/api/v1/persons/4', ['bio' => 'سيرة جديدة', 'version' => 1])->assertOk();
    $this->actingAs($this->admin, 'sanctum')->putJson('/api/v1/persons/5', ['bio' => 'سيرة أخرى', 'version' => 1])->assertOk();
    $d = $delta()->assertOk();
    expect(ids($d->json('persons')))->toBe([4])->and($d->json('deleted.persons'))->toBe([5]);
    expect(readable($d->getContent()))->not->toContain('سيرة أخرى');

    // A branch of three generations moved under his son: rows that did not change enter.
    $this->actingAs($this->admin, 'sanctum')->putJson('/api/v1/persons/8', ['father_id' => 7, 'marriage_id' => null, 'version' => 1])->assertOk();
    $delta()->assertStatus(410);
    $snap = $as()->getJson('/api/v1/tree/snapshot')->json();
    expect(ids($snap['persons']))->toBe([3, 4, 6, 7, 8, 9]);

    // And moved away again: they leave, though only one row changed.
    $this->actingAs($this->admin, 'sanctum')->putJson('/api/v1/persons/8', ['father_id' => 5, 'version' => 2])->assertOk();
    $delta()->assertStatus(410);
    expect(ids($as()->getJson('/api/v1/tree/snapshot')->json('persons')))->toBe([3, 4, 6, 7]);
});

it('gives no card, file, search result or count of what he may not see', function () {
    $p5 = Person::find(5);
    $p5->update(['narration_path' => 'persons/5/n.mp3']);
    Storage::disk('narrations')->put('persons/5/n.mp3', 'x');
    $image = PersonImage::query()->create(['person_id' => 5, 'path' => 'persons/5/images/a.jpg', 'title' => 'صفحة من كتاب مختار']);
    Storage::disk('narrations')->put('persons/5/images/a.jpg', 'x');
    $as = $this->actingAs($this->viewer, 'sanctum');

    $as->getJson('/api/v1/persons/5')->assertStatus(403)->assertJsonPath('message', 'هذا الاسم خارج ما يُسمح لك برؤيته.');
    $as->getJson('/api/v1/persons/3')->assertOk()->assertJsonPath('father_id', null);
    $as->getJson('/api/v1/persons/5/narration/file')->assertStatus(403);
    $as->getJson("/api/v1/person-images/{$image->id}/file")->assertStatus(403);
    expect($as->getJson('/api/v1/persons/search?q=سالم')->json('data'))->toHaveCount(1);
    expect($as->getJson('/api/v1/persons/search?q=مختار')->json('data'))->toBe([]);
    $offline = readable($as->getJson('/api/v1/offline')->assertOk()->getContent());
    $places = readable($as->getJson('/api/v1/stats/locations')->assertOk()->getContent());
    foreach (HIDDEN as $word) {
        expect($offline)->not->toContain($word)->and($places)->not->toContain($word);
    }
});

// Every GET a signed-in account can reach, with ids he may see: none may name
// someone he may not. A new endpoint is walked here by itself.
it('leaks no hidden name through any read endpoint', function (?int $branch) {
    // Wider (owner, 2026-12-22): his father's branch with a half-brother in
    // it; his uncle's branch beside it stays as hidden.
    $viewer = $this->viewer;
    $seen = 4;
    if ($branch !== null) {
        $second = $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons/4/marriages', ['wife_name' => 'زوجة ثانية', 'origin_type' => 'outside'])->json('id');
        $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons', ['first_name' => 'حمد', 'gender' => 'male', 'father_id' => 4, 'marriage_id' => $second])->assertCreated();
        $viewer = scoped('viewer', 6, 3, $branch);
        $seen = 5;
    }
    Storage::fake('exports');
    $export = $this->actingAs($viewer, 'sanctum')->postJson('/api/v1/exports', ['format' => 'json'])->assertStatus(202)->json('id');
    $image = PersonImage::query()->create(['person_id' => 7, 'path' => 'persons/7/images/a.jpg', 'title' => 'صورة']);
    Storage::disk('narrations')->put('persons/7/images/a.jpg', 'x');
    $message = \App\Models\ChatMessage::query()->create(['author_user_id' => $viewer->id, 'author_name' => 'x', 'body' => 'مرحبا']);
    $document = Document::query()->create(['title' => 'مشجرة', 'path' => 'documents/a.jpg']);
    $document->persons()->sync([7, 8]);
    Storage::disk('narrations')->put('documents/a.jpg', 'x');
    $params = ['id' => 7, 'person' => 7, 'image' => $image->id, 'export' => $export, 'user' => $viewer->id, 'message' => $message->id, 'document' => $document->id];

    $walked = 0;
    foreach (Route::getRoutes() as $route) {
        if (! in_array('GET', $route->methods(), true) || ! str_starts_with($route->uri(), 'api/v1/')
            || ! in_array('auth:sanctum', $route->gatherMiddleware(), true)) {
            continue;
        }
        $uri = preg_replace_callback('/\{(\w+)\}/', fn ($m) => $params[$m[1]], $route->uri());
        $query = str_contains($uri, 'tree/changes') ? '?since=0&scope=x' : (str_contains($uri, 'search') ? '?q=ا' : '');
        $body = readable($this->actingAs($viewer, 'sanctum')->get('/'.$uri.$query, ['Accept' => 'application/json'])->getContent());
        foreach (HIDDEN as $word) {
            expect(str_contains($body, $word))->toBeFalse("GET /$uri names $word");
        }
        $walked++;
    }
    expect($walked)->toBeGreaterThan(15);
    // The check can see a name: the same walk's snapshot names them for an account that sees all.
    expect(readable($this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/tree/snapshot')->getContent()))->toContain('مختار');

    // The export file itself.
    $content = Storage::disk('exports')->get(\App\Models\Export::find($export)->path);
    expect(json_decode($content, true)['totalPersons'])->toBe($seen);
    foreach (HIDDEN as $word) {
        expect($content)->not->toContain($word);
    }
})->with(['his own' => [null], 'his father branch' => [4]]);

// The one deliberate exception: المحادثات names every subscriber's account
// by the name the super admin typed (often four parts), never his person
// record or line, so anyone may write to anyone. The owner chose the full
// name over the first name alone (2026-12-21).
it('names every subscriber account in المحادثات, a line-scoped one too, and nothing more', function () {
    $other = scoped('member', 5, null);
    $other->forceFill(['name' => 'مختار'])->save();
    $peers = $this->actingAs($this->viewer, 'sanctum')->getJson('/api/v1/chat/peers')->assertOk()->json('data');
    expect(collect($peers)->firstWhere('id', $other->id))->toBe(['id' => $other->id, 'name' => 'مختار']);
});

// The second exception (owner, 2026-12-24: «ليراه الأعضاء»): every account
// reads every document of «الوثائق والمصادر», since a picture cannot be cut to
// his part. What the super admin wrote about it shows whole; of the names it
// is linked to he gets only the ids he sees.
it('shows every document to a line-scoped account, linked only to the names he sees', function () {
    $document = Document::query()->create(['title' => 'مشجرة بخط اليد', 'note' => 'من كتاب قديم', 'path' => 'documents/a.jpg']);
    $document->persons()->sync([7, 8, 9]);
    $alone = Document::query()->create(['title' => 'وثيقة أخرى', 'path' => 'documents/b.jpg']);
    $alone->persons()->sync([8]);

    $list = collect($this->actingAs($this->viewer, 'sanctum')->getJson('/api/v1/documents')->assertOk()->json('data'));
    expect($list->pluck('id')->sort()->values()->all())->toBe([$document->id, $alone->id])
        ->and($list->firstWhere('id', $document->id)['person_ids'])->toBe([7])
        ->and($list->firstWhere('id', $document->id)['note'])->toBe('من كتاب قديم')
        ->and($list->firstWhere('id', $alone->id)['person_ids'])->toBe([]);
    $offline = $this->actingAs($this->viewer, 'sanctum')->getJson('/api/v1/offline')->json('sections.documents.data');
    expect(collect($offline)->firstWhere('id', $document->id)['person_ids'])->toBe([7]);
    expect($this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/documents')->json('data.1.person_ids'))->toBe([7, 8, 9]);
});

it('lets a viewer change nothing', function () {
    $as = $this->actingAs($this->viewer, 'sanctum');
    $as->putJson('/api/v1/persons/7', ['bio' => 'x', 'version' => 1])->assertStatus(403)->assertJsonPath('message', 'صلاحيتك عرض فقط.');
    $as->postJson('/api/v1/persons', ['first_name' => 'ولد', 'gender' => 'male', 'father_id' => 7])->assertStatus(403);
    $as->postJson('/api/v1/events', ['type' => 'gathering', 'title' => 'لقاء'])->assertStatus(403);
    $as->getJson('/api/v1/persons/7')->assertOk()->assertJsonPath('can.update', false)->assertJsonPath('can.add_child', false);
});

// "أولاده فقط ولا يستطيع الإضافة على أي أفرع أخرى مثل إخوته".
it('adds in his own branch only, directly or through review', function () {
    $supervisor = scoped('branch_supervisor', 6, 3);
    $member = scoped('member', 6, 3);
    $child = fn (int $father) => ['first_name' => 'ولد', 'gender' => 'male', 'father_id' => $father];

    $this->actingAs($supervisor, 'sanctum')->postJson('/api/v1/persons', $child(7))->assertCreated();
    $this->actingAs($member, 'sanctum')->postJson('/api/v1/persons', $child(7))->assertStatus(202);
    // His father's line and his uncle's branch are not his.
    $this->actingAs($supervisor, 'sanctum')->postJson('/api/v1/persons', $child(4))->assertStatus(403);
    $this->actingAs($member, 'sanctum')->postJson('/api/v1/persons', $child(5))->assertStatus(403);
    $this->actingAs($supervisor, 'sanctum')->putJson('/api/v1/persons/4', ['bio' => 'x', 'version' => 1])->assertStatus(403);
    $this->actingAs($supervisor, 'sanctum')->putJson('/api/v1/persons/7', ['bio' => 'سيرة', 'version' => 1])->assertOk();
    // Nor may he name someone he cannot see.
    $hidden = $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons', ['first_name' => 'زينب', 'gender' => 'female', 'father_id' => 5])->json('id');
    $this->actingAs($supervisor, 'sanctum')->postJson('/api/v1/persons', [...$child(7), 'mother_id' => $hidden])
        ->assertStatus(403)->assertJsonPath('message', 'هذا الاسم خارج ما يُسمح لك برؤيته.');
    $this->actingAs($supervisor, 'sanctum')->postJson('/api/v1/persons/7/marriages', ['wife_name' => 'زوجة', 'origin_type' => 'inside', 'wife_id' => $hidden])
        ->assertStatus(403);
    // Nor in a wife he proposes.
    $this->actingAs($member, 'sanctum')->postJson('/api/v1/persons/7/marriages', ['wife_name' => 'زوجة', 'origin_type' => 'inside', 'wife_id' => $hidden])
        ->assertStatus(403)->assertJsonPath('message', 'هذا الاسم خارج ما يُسمح لك برؤيته.');
});

it('keeps the ceiling and the branch when they are merged into another record', function () {
    $u = scoped('viewer', 6, 4);
    $u->update(['view_root_person_id' => 10, 'view_branch_person_id' => 10]);
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons/10/merge', ['target_id' => 4])->assertOk();
    expect($u->fresh()->view_root_person_id)->toBe(4)->and($u->fresh()->view_branch_person_id)->toBe(4);
});
