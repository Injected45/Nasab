<?php

use App\Http\Middleware\Idempotency;
use App\Models\AuditLog;
use App\Models\ChangeRequest;
use App\Models\Marriage;
use App\Models\Person;
use App\Models\User;
use App\Services\TreeVersion;
use Database\Seeders\DevFamilySeeder;
use Illuminate\Support\Facades\DB;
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
