<?php

use App\Models\Suggestion;
use App\Models\User;
use App\Support\SensitiveFields;
use Database\Seeders\DevFamilySeeder;
use Illuminate\Support\Str;

/*
 * «مقترحاتي» → «مقترحات الأعضاء» (owner, 2026-12-23): a title of 30 letters
 * at most and a suggestion of 400, read by the administration, marked and
 * answered in writing.
 */
beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->admin = User::factory()->admin()->create();
    $this->member = User::factory()->member()->create(['name' => 'المهدي عبدالله']);
    $this->other = User::factory()->member()->create();
    $this->send = fn (User $u, array $body) => $this->actingAs($u, 'sanctum')->postJson('/api/v1/suggestions', $body);
});

it('takes a title and a suggestion, counted in letters, with the reasons in Arabic', function () {
    // Letters with marks are counted as the app counts them: each code point.
    ($this->send)($this->member, ['title' => str_repeat('ب', 30), 'body' => str_repeat('م', 400)])->assertCreated()
        ->assertJsonPath('status', 'new')
        ->assertJsonPath('author.name', 'المهدي عبدالله');

    $r = ($this->send)($this->member, ['title' => str_repeat('ب', 31), 'body' => str_repeat('م', 401)])->assertUnprocessable();
    expect($r->json('errors.title.0'))->toBe('عنوان المقترح لا يزيد على 30 حرفاً.')
        ->and($r->json('errors.body.0'))->toBe('المقترح لا يزيد على 400 حرف.');
    $r = ($this->send)($this->member, ['title' => '  ', 'body' => ''])->assertUnprocessable();
    expect($r->json('errors.title.0'))->toBe('اكتب عنوان المقترح.')
        ->and($r->json('errors.body.0'))->toBe('اكتب المقترح.');
    expect(Suggestion::query()->count())->toBe(1);
});

it('shows a subscriber his own, and the administration all of them, newest first', function () {
    ($this->send)($this->member, ['title' => 'مقترح أول', 'body' => 'نص'])->assertCreated();
    ($this->send)($this->other, ['title' => 'مقترح غيره', 'body' => 'نص'])->assertCreated();
    ($this->send)($this->member, ['title' => 'مقترح ثان', 'body' => 'نص'])->assertCreated();

    $mine = $this->actingAs($this->member, 'sanctum')->getJson('/api/v1/suggestions')->assertOk()->json('data');
    expect(array_column($mine, 'title'))->toBe(['مقترح ثان', 'مقترح أول']);
    $all = $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/suggestions')->assertOk()->json('data');
    expect(array_column($all, 'title'))->toBe(['مقترح ثان', 'مقترح غيره', 'مقترح أول']);
});

it('lets only the administration mark and answer, and keeps a followed-up one followed up', function () {
    $id = ($this->send)($this->member, ['title' => 'تحسين', 'body' => 'نص'])->json('id');
    $put = fn (User $u, array $body) => $this->actingAs($u, 'sanctum')->putJson("/api/v1/suggestions/$id", $body);

    $put($this->member, ['status' => 'done'])->assertForbidden()->assertJsonPath('message', 'متابعة المقترحات للإدارة العليا فقط.');

    $read = $put($this->admin, ['status' => 'read'])->assertOk()->assertJsonPath('status', 'read');
    expect($read->json('read_at'))->not->toBeNull()->and($read->json('done_at'))->toBeNull();

    $put($this->admin, ['reply' => 'شكراً، سننظر فيه.'])->assertOk()
        ->assertJsonPath('reply', 'شكراً، سننظر فيه.')
        ->assertJsonPath('status', 'read');
    $put($this->admin, ['status' => 'done'])->assertOk()->assertJsonPath('status', 'done');
    // A late «read» (sent from a device that was offline) does not undo it.
    $put($this->admin, ['status' => 'read'])->assertOk()->assertJsonPath('status', 'done');
    $put($this->admin, ['reply' => str_repeat('ر', 401)])->assertUnprocessable()
        ->assertJsonPath('errors.reply.0', 'الرد لا يزيد على 400 حرف.');

    // He reads the answer and the marks in «مقترحاتي».
    $mine = $this->actingAs($this->member, 'sanctum')->getJson('/api/v1/suggestions')->json('data.0');
    expect([$mine['status'], $mine['reply']])->toBe(['done', 'شكراً، سننظر فيه.'])
        ->and($mine['replied_at'])->not->toBeNull();

    $put($this->admin, ['reply' => ''])->assertOk()->assertJsonPath('reply', null)->assertJsonPath('replied_at', null);
});

it('answers the second send of the same write as the first, without a second suggestion', function () {
    $key = (string) Str::uuid();
    $first = $this->actingAs($this->member, 'sanctum')
        ->postJson('/api/v1/suggestions', ['title' => 'مرة', 'body' => 'نص'], ['Idempotency-Key' => $key])->assertCreated();
    $again = $this->actingAs($this->member, 'sanctum')
        ->postJson('/api/v1/suggestions', ['title' => 'مرة', 'body' => 'نص'], ['Idempotency-Key' => $key])->assertCreated();

    expect($again->json('id'))->toBe($first->json('id'))
        ->and(Suggestion::query()->count())->toBe(1);
});

it('keeps them on the device: his own for a subscriber, all for the administration', function () {
    ($this->send)($this->member, ['title' => 'لي', 'body' => 'نص'])->assertCreated();
    ($this->send)($this->other, ['title' => 'لغيري', 'body' => 'نص'])->assertCreated();
    $pack = function (User $u) {
        SensitiveFields::flush();

        return $this->actingAs($u, 'sanctum')->getJson('/api/v1/offline')->assertOk()->json('sections.suggestions.data');
    };

    expect(array_column($pack($this->member), 'title'))->toBe(['لي'])
        ->and(array_column($pack($this->admin), 'title'))->toBe(['لغيري', 'لي']);
});
