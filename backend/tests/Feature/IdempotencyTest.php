<?php

use App\Http\Middleware\Idempotency;
use App\Models\AuditLog;
use App\Models\ChangeRequest;
use App\Models\Marriage;
use App\Models\Person;
use App\Models\PersonImage;
use App\Models\User;
use App\Services\TreeVersion;
use Database\Seeders\DevFamilySeeder;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

/*
 * The app sends a write saved offline again until it gets an answer. The same
 * key must never add the same person twice.
 */
beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->admin = User::factory()->admin()->create();
    $this->member = User::factory()->member()->create();
    $this->key = (string) Str::uuid();
    $this->send = fn (User $u, string $method, string $url, array $data, ?string $key = null) => $this
        ->actingAs($u, 'sanctum')
        ->json($method, "/api/v1/$url", $data, [Idempotency::HEADER => $key ?? $this->key]);
});

$draft = ['first_name' => 'يوسف', 'father_id' => 7];

it('adds a person once however many times the same write arrives', function () use ($draft) {
    $first = ($this->send)($this->admin, 'POST', 'persons', $draft)->assertCreated();
    $version = app(TreeVersion::class)->current();
    $again = ($this->send)($this->admin, 'POST', 'persons', $draft)->assertCreated();

    expect($again->json())->toEqual($first->json())
        ->and($again->headers->get(Idempotency::REPLAYED))->toBe('true')
        ->and(Person::where('first_name', 'يوسف')->count())->toBe(1)
        ->and(AuditLog::where('action', 'person.created')->count())->toBe(1)
        ->and(app(TreeVersion::class)->current())->toBe($version);
});

it('adds two people of the same name when the keys differ', function () use ($draft) {
    ($this->send)($this->admin, 'POST', 'persons', $draft)->assertCreated();
    ($this->send)($this->admin, 'POST', 'persons', $draft, (string) Str::uuid())->assertCreated();

    expect(Person::where('first_name', 'يوسف')->count())->toBe(2);
});

it('leaves writes without a key as they were', function () use ($draft) {
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons', $draft)->assertCreated();

    expect(DB::table('idempotency_keys')->count())->toBe(0);
});

it('answers a repeated edit instead of reporting a conflict', function () {
    $body = ['nickname' => 'الشيخ', 'version' => Person::find(9)->version];
    $first = ($this->send)($this->admin, 'PUT', 'persons/9', $body)->assertOk();
    // The app may have synced meanwhile and send the newer version.
    ($this->send)($this->admin, 'PUT', 'persons/9', [...$body, 'version' => $first->json('version')])
        ->assertOk()->assertJsonPath('version', $first->json('version'));

    expect(Person::find(9)->version)->toBe($first->json('version'));
});

it('adds a wife once', function () {
    $body = ['wife_name' => 'سعاد', 'origin_type' => 'outside'];
    $id = ($this->send)($this->admin, 'POST', 'persons/7/marriages', $body)->assertCreated()->json('id');
    ($this->send)($this->admin, 'POST', 'persons/7/marriages', $body)->assertCreated()->assertJsonPath('id', $id);

    expect(Marriage::where('wife_name', 'سعاد')->count())->toBe(1);
});

it('sends a member proposal for review once', function () use ($draft) {
    ($this->send)($this->member, 'POST', 'persons', $draft)->assertStatus(202);
    ($this->send)($this->member, 'POST', 'persons', $draft)->assertStatus(202);

    expect(ChangeRequest::count())->toBe(1);
});

it('keeps no key for a refused write, so it can be corrected and sent again', function () {
    $stale = ['nickname' => 'الشيخ', 'version' => 99];
    ($this->send)($this->admin, 'PUT', 'persons/9', $stale)->assertStatus(409);
    expect(DB::table('idempotency_keys')->count())->toBe(0);

    ($this->send)($this->admin, 'PUT', 'persons/9', [...$stale, 'version' => Person::find(9)->version])->assertOk();
    expect(Person::find(9)->nickname)->toBe('الشيخ');
});

it('keeps the keys of two accounts apart', function () use ($draft) {
    $other = User::factory()->admin()->create();
    ($this->send)($this->admin, 'POST', 'persons', $draft)->assertCreated();
    ($this->send)($other, 'POST', 'persons', $draft)->assertCreated()->assertHeaderMissing(Idempotency::REPLAYED);

    expect(Person::where('first_name', 'يوسف')->count())->toBe(2);
});

it('refuses a key that is not a uuid, or one used for another write', function () use ($draft) {
    ($this->send)($this->admin, 'POST', 'persons', $draft, 'abc')->assertStatus(422);

    ($this->send)($this->admin, 'POST', 'persons', $draft)->assertCreated();
    ($this->send)($this->admin, 'PUT', 'persons/9', ['nickname' => 'أ', 'version' => 1])->assertStatus(422);
    expect(Person::find(9)->nickname)->not->toBe('أ');
});

it('forgets old keys', function () use ($draft) {
    ($this->send)($this->admin, 'POST', 'persons', $draft)->assertCreated();
    expect(Idempotency::prune())->toBe(0);

    DB::table('idempotency_keys')->update(['created_at' => now()->subDays(91)]);
    expect(Idempotency::prune())->toBe(1);
});

/*
 * The second copy of a delete finds nothing to delete. It must still get the
 * first answer: an error would look like a refusal to the app.
 */
it('answers a repeated delete, merge or withdrawal like the first time', function (Closure $write) {
    Storage::fake('narrations');
    $this->actingAs($this->admin, 'sanctum');
    [$method, $url, $data] = Closure::bind($write, $this)();
    $first = ($this->send)($this->admin, $method, $url, $data)->assertSuccessful();
    $logs = AuditLog::count();
    $again = ($this->send)($this->admin, $method, $url, $data);

    expect($again->getStatusCode())->toBe($first->getStatusCode())
        ->and($again->getContent())->toBe($first->getContent())
        ->and($again->headers->get(Idempotency::REPLAYED))->toBe('true')
        ->and(AuditLog::count())->toBe($logs);
})->with([
    'person' => [fn () => ['DELETE', 'persons/9', []]],
    'father' => [fn () => ['POST', 'persons/1/father', ['first_name' => 'أعلى']]],
    'merge' => [fn () => ['POST', 'persons/9/merge', ['target_id' => 8]]],
    'event' => [fn () => ['DELETE', 'events/'.$this->postJson('/api/v1/events', ['type' => 'gathering', 'title' => 'لقاء'])->json('id'), []]],
    'picture' => [fn () => ['DELETE', 'persons/7/images/'.$this->post('/api/v1/persons/7/images', [
        'file' => UploadedFile::fake()->create('p.jpg', 20, 'image/jpeg'), 'title' => 'كتاب',
    ])->json('images.0.id'), []]],
    'narration' => [function () {
        $this->post('/api/v1/persons/7/narration', ['file' => UploadedFile::fake()->create('s.mp3', 9, 'audio/mpeg'), 'title' => 'وصية']);

        return ['DELETE', 'persons/7/narration', []];
    }],
    'approval' => [function () {
        $id = $this->actingAs($this->member, 'sanctum')->postJson('/api/v1/persons', ['first_name' => 'يوسف', 'father_id' => 7])->json('change_request.id');

        return ['POST', "change-requests/$id/approve", []];
    }],
    'password' => [fn () => ['PUT', 'me/password', [
        'current_password' => 'password', 'password' => 'new-password', 'password_confirmation' => 'new-password',
    ]]],
]);

it('uploads a file once however many times it arrives', function () {
    Storage::fake('narrations');
    $send = fn () => $this->actingAs($this->admin, 'sanctum')->post('/api/v1/persons/7/images', [
        'file' => UploadedFile::fake()->create('p.jpg', 20, 'image/jpeg'), 'title' => 'كتاب',
    ], [Idempotency::HEADER => $this->key, 'Accept' => 'application/json'])->assertOk();
    $id = $send()->json('images.0.id');
    $send()->assertJsonCount(1, 'images')->assertJsonPath('images.0.id', $id);

    expect(PersonImage::count())->toBe(1)
        ->and(Storage::disk('narrations')->allFiles())->toHaveCount(1);
});

it('keeps the file of a delete that is not final', function () {
    Storage::fake('narrations');
    $this->actingAs($this->admin, 'sanctum')->post('/api/v1/persons/7/images', ['file' => UploadedFile::fake()->create('p.jpg', 20, 'image/jpeg'), 'title' => 'كتاب']);
    $path = PersonImage::query()->value('path');
    DB::beginTransaction();
    $this->deleteJson('/api/v1/persons/7/images/'.PersonImage::query()->value('id'))->assertOk();
    Storage::disk('narrations')->assertExists($path);
    DB::commit();
    Storage::disk('narrations')->assertMissing($path);
});
