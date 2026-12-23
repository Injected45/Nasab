<?php

use App\Models\Person;
use App\Models\Setting;
use App\Models\Suggestion;
use App\Models\User;
use Database\Seeders\DevFamilySeeder;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;
use Laravel\Sanctum\PersonalAccessToken;

// Owner, 2026-12-23: a «حذف» button in each account. The account is stopped
// and the app closes for him; it opens again only if he is registered anew.
// Nothing of the tree moves.
beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->admin = User::factory()->admin()->create();
    $this->member = User::factory()->member()->create(['phone' => '+218925550001', 'linked_person_id' => 7]);
    $this->delete = fn (User $u, array $headers = []) => $this->actingAs($this->admin, 'sanctum')
        ->deleteJson("/api/v1/users/{$u->id}", [], $headers);
});

it('stops and signs out the account, frees its phone, and leaves the tree as it was', function () {
    $this->member->createToken('phone');
    $persons = Person::query()->count();
    $treeVersion = Setting::get('tree_version', 0);

    ($this->delete)($this->member)->assertNoContent();

    $gone = $this->member->fresh();
    expect($gone->is_active)->toBeFalse()
        ->and($gone->removed_at)->not->toBeNull()
        ->and($gone->phone)->toBeNull()
        ->and(PersonalAccessToken::where('tokenable_id', $gone->id)->count())->toBe(0)
        ->and(Person::query()->count())->toBe($persons)
        ->and(Setting::get('tree_version', 0))->toBe($treeVersion);
    $this->assertDatabaseHas('audit_logs', ['action' => 'user.deleted', 'subject_id' => $gone->id]);
});

it('takes him out of the lists, and his phone gets no code', function () {
    ($this->delete)($this->member)->assertNoContent();

    $ids = collect($this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/users')->assertOk()->json('data'))->pluck('id');
    expect($ids)->not->toContain($this->member->id);
    $pack = $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/offline')->assertOk()->json('sections');
    expect(collect($pack['users']['data'])->pluck('id'))->not->toContain($this->member->id);

    config(['services.whatsapp' => ['url' => 'https://gateway.test', 'token' => 't', 'session' => 'company']]);
    Http::fake();
    $this->postJson('/api/v1/auth/code', ['phone' => '0925550001'])
        ->assertStatus(422)->assertJsonPath('message', 'هذا الرقم غير مسجل في التطبيق. تواصل مع إدارة التطبيق لتسجيلك.');
    Http::assertNothingSent();
});

it('registers the same phone again as a new account', function () {
    ($this->delete)($this->member)->assertNoContent();

    $id = $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/users', [
        'name' => 'المهدي', 'phone' => '0925550001', 'role' => 'member', 'linked_person_id' => 7,
    ])->assertCreated()->assertJsonPath('is_active', true)->json('id');
    expect($id)->not->toBe($this->member->id);
});

it('keeps his name on what he wrote', function () {
    Suggestion::query()->create(['user_id' => $this->member->id, 'title' => 'عنوان', 'body' => 'نص']);
    ($this->delete)($this->member)->assertNoContent();

    $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/suggestions')->assertOk()
        ->assertJsonPath('data.0.author.name', $this->member->name);
});

it('is the super admin\'s, never his own account, and only once', function () {
    $this->actingAs(User::factory()->supervisor(4)->create(), 'sanctum')
        ->deleteJson("/api/v1/users/{$this->member->id}")->assertStatus(403);
    ($this->delete)($this->admin)->assertStatus(422)->assertJsonPath('errors.user.0', 'لا يمكنك حذف حسابك.');

    // The same write sent again gets its first answer; another finds him gone.
    $key = (string) Str::uuid();
    ($this->delete)($this->member, ['Idempotency-Key' => $key])->assertNoContent();
    ($this->delete)($this->member, ['Idempotency-Key' => $key])->assertNoContent();
    ($this->delete)($this->member)->assertNotFound();
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/users/{$this->member->id}", ['is_active' => true])
        ->assertNotFound();
});
