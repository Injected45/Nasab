<?php

use App\Models\AuditLog;
use App\Models\ChangeRequest;
use App\Models\Person;
use App\Models\PersonImage;
use App\Models\Setting;
use App\Models\User;
use App\Support\SensitiveFields;
use Database\Seeders\DevFamilySeeder;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;

/*
 * What a device keeps besides the tree, to work without internet. Each section
 * must hold what the matching screen would show this viewer, and no more.
 */
beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    Storage::fake('narrations');
    $this->admin = User::factory()->admin()->create();
    $this->supervisor = User::factory()->supervisor(4)->create();
    $this->member = User::factory()->member()->create();
    $this->pack = function (User $u, array $known = []) {
        SensitiveFields::flush();

        return $this->actingAs($u, 'sanctum')
            ->getJson('/api/v1/offline?'.http_build_query(['known' => $known]))->assertOk()->json('sections');
    };
    $this->file = fn (User $u, string $what, UploadedFile $file) => $this->actingAs($u, 'sanctum')
        ->post("/api/v1/persons/7/$what", ['file' => $file, 'title' => 'وصية الجد'], ['Accept' => 'application/json'])->assertOk();
});

it('gives each role the sections of the screens it can open', function () {
    expect(array_keys(($this->pack)($this->admin)))->toEqualCanonicalizing(['media', 'requests', 'suggestions', 'documents', 'private', 'users', 'activity', 'history'])
        ->and(array_keys(($this->pack)($this->supervisor)))->toEqualCanonicalizing(['media', 'requests', 'suggestions', 'documents', 'private'])
        ->and(array_keys(($this->pack)($this->member)))->toEqualCanonicalizing(['media', 'requests', 'suggestions', 'documents']);
});

it('gives phones and national ids only to those who may see them', function () {
    Person::find(6)->forceFill(['national_id' => '119900000001'])->save();
    $row = collect(($this->pack)($this->supervisor)['private']['data'])->firstWhere('id', 6);
    expect($row)->toBe(['id' => 6, 'phone' => '+218-91-0000001', 'national_id' => '119900000001']);

    Setting::put('hide_sensitive_for_members', false);
    expect(($this->pack)($this->member))->toHaveKey('private');
    Setting::put('hide_sensitive_for_members', true);
    expect(json_encode(($this->pack)($this->member)))->not->toContain('0000001');
});

it('sends a section again only when it changed', function () {
    $first = ($this->pack)($this->admin);
    $known = array_map(fn ($s) => $s['hash'], $first);
    $again = ($this->pack)($this->admin, $known);
    expect($again['private'])->not->toHaveKey('data')
        ->and($again['private']['hash'])->toBe($known['private'])
        ->and($again['media'])->not->toHaveKey('data');

    Person::find(7)->forceFill(['phone' => '0911111111'])->save();
    $changed = ($this->pack)($this->admin, $known);
    expect(collect($changed['private']['data'])->firstWhere('id', 7)['phone'])->toBe('0911111111')
        ->and($changed['media'])->not->toHaveKey('data');
});

it('lists the recordings and pictures, and hands over their files', function () {
    ($this->file)($this->admin, 'images', UploadedFile::fake()->create('page.jpg', 20, 'image/jpeg'));
    ($this->file)($this->admin, 'narration', UploadedFile::fake()->create('story.mp3', 20, 'audio/mpeg'));
    $row = collect(($this->pack)($this->member)['media']['data'])->firstWhere('id', 7);
    $image = PersonImage::query()->firstOrFail();
    expect($row['images'])->toBe([['id' => $image->id, 'title' => 'وصية الجد']])
        ->and($row['narration'])->toMatchArray(['title' => 'وصية الجد', 'ext' => 'mp3'])
        ->and(json_encode($row))->not->toContain('signature');

    $this->get("/api/v1/person-images/{$image->id}/file")->assertOk();
    $this->get('/api/v1/persons/7/narration/file')->assertOk();
    $this->get('/api/v1/persons/8/narration/file')->assertNotFound();

    // Another recording has another key, so the device fetches it.
    ($this->file)($this->admin, 'narration', UploadedFile::fake()->create('other.mp3', 30, 'audio/mpeg'));
    $next = collect(($this->pack)($this->member)['media']['data'])->firstWhere('id', 7);
    expect($next['narration']['key'])->not->toBe($row['narration']['key']);
});

it('hands no file to someone who is not signed in', function () {
    ($this->file)($this->admin, 'images', UploadedFile::fake()->create('page.jpg', 20, 'image/jpeg'));
    $this->app['auth']->forgetGuards();
    $this->getJson('/api/v1/person-images/'.PersonImage::query()->value('id').'/file')->assertUnauthorized();
    $this->getJson('/api/v1/persons/7/narration/file')->assertUnauthorized();
    $this->getJson('/api/v1/offline')->assertUnauthorized();
});

it('does not count the files against the limit of the rest', function () {
    ($this->file)($this->admin, 'images', UploadedFile::fake()->create('page.jpg', 20, 'image/jpeg'));
    $url = '/api/v1/person-images/'.PersonImage::query()->value('id').'/file';
    $this->actingAs($this->member, 'sanctum');
    foreach (range(1, 125) as $_) {
        $this->get($url)->assertOk();
    }
    $this->getJson('/api/v1/me')->assertOk();
});

it('gives an approver what waits and anyone else his own requests', function () {
    $other = User::factory()->member()->create();
    foreach ([$this->member, $other] as $u) {
        $this->actingAs($u, 'sanctum')->putJson('/api/v1/persons/6', ['bio' => 'تعديل '.$u->id, 'version' => 1])->assertStatus(202);
    }
    ChangeRequest::query()->where('requested_by', $other->id)->update(['status' => 'rejected']);

    $admin = ($this->pack)($this->admin)['requests']['data'];
    $own = ($this->pack)($other)['requests']['data'];
    expect($admin)->toHaveCount(1)->and($admin[0]['requested_by']['id'])->toBe($this->member->id)
        ->and($admin[0]['current'])->toHaveKey('bio')
        ->and($own)->toHaveCount(1)->and($own[0]['status'])->toBe('rejected')
        ->and($own[0]['current'])->toBeNull();
});

it('gives a super admin the accounts, what they did, and the history without values', function () {
    $version = Person::find(6)->version;
    $this->actingAs($this->admin, 'sanctum')
        ->putJson('/api/v1/persons/6', ['phone' => '0922222222', 'nickname' => 'الشيخ', 'version' => $version])->assertOk();
    $pack = ($this->pack)($this->admin);

    expect(collect($pack['users']['data'])->pluck('id'))->toContain($this->member->id)
        ->and(json_encode($pack['users']))->not->toContain('password')
        // The device orders «إدارة المستخدمين» by it (owner, 2026-12-24).
        ->and($pack['users']['data'][0])->toHaveKeys(['first_login_at', 'last_login_at', 'last_seen_at']);
    $activity = collect($pack['activity']['data'])->firstWhere('user_id', $this->admin->id);
    expect($activity['data'][0]['action'])->toBe('person.updated')->and($activity['meta']['edited'])->toBe(1);
    $history = collect($pack['history']['data'])->firstWhere('person_id', 6);
    expect($history['data'][0]['fields'])->toEqualCanonicalizing(['phone', 'nickname'])
        ->and($history['data'][0]['user']['id'])->toBe($this->admin->id)
        ->and(json_encode([$pack['history'], $pack['activity']]))->not->toContain('0922222222');
});

it('keeps the twenty newest changes of each person', function () {
    foreach (range(1, 25) as $n) {
        AuditLog::query()->create(['user_id' => $this->admin->id, 'action' => 'person.updated', 'subject_type' => 'person',
            'subject_id' => 6, 'before' => ['nickname' => 'أ'], 'after' => ['nickname' => "ب$n"]]);
    }
    $history = collect(($this->pack)($this->admin)['history']['data'])->firstWhere('person_id', 6);
    expect($history['data'])->toHaveCount(20);
});
