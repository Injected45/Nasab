<?php

use App\Enums\Role;
use App\Http\Middleware\Idempotency;
use App\Models\AuditLog;
use App\Models\ChatMessage;
use App\Models\User;
use App\Services\TreeVersion;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

/*
 * المحادثات: المجلس for everyone, a thread between each subscriber and the
 * administration, and conversations between two subscribers that nobody else
 * reads, the super admin included. Ported from the العدايل app's rules.
 */
beforeEach(function () {
    Storage::fake('narrations');
    $this->admin = User::factory()->admin()->create(['name' => 'مدير النظام']);
    $this->ali = User::factory()->member()->create(['name' => 'علي']);
    $this->omar = User::factory()->member()->create(['name' => 'عمر']);
    $this->zaid = User::factory()->create(['name' => 'زيد', 'role' => Role::Viewer]);
    $this->say = function (User $u, array $data, array $headers = []) {
        return $this->actingAs($u, 'sanctum')->postJson('/api/v1/chat/messages', $data, $headers);
    };
    $this->read = function (User $u, string $query = '') {
        return $this->actingAs($u, 'sanctum')->getJson('/api/v1/chat/messages'.$query);
    };
    // A real file, so its type is read from its bytes as on the server
    // (a fake upload reports whatever type it is given).
    $this->clip = function (string $kind, string $name) {
        $box = fn (string $type, string $body) => pack('N', strlen($body) + 8).$type.$body;
        $bytes = match ($kind) {
            'android' => $box('ftyp', 'isom'.pack('N', 512).'isomiso2mp41').$box('mdat', str_repeat("\0", 256)),
            'chrome' => "\x1A\x45\xDF\xA3\x9F\x42\x86\x81\x01\x42\xF7\x81\x01\x42\xF2\x81\x04\x42\xF3\x81\x08"
                ."\x42\x82\x84webm\x42\x87\x81\x04\x42\x85\x81\x02".str_repeat("\0", 256),
            'page' => '<html><body><script>alert(1)</script></body></html>',
        };
        $path = tempnam(sys_get_temp_dir(), 'clip');
        file_put_contents($path, $bytes);

        return new UploadedFile($path, $name, null, null, true);
    };
});

it('posts in المجلس for every account, a viewer too, and everyone reads it', function () {
    ($this->say)($this->zaid, ['room' => 'hall', 'body' => '  السلام عليكم  '])->assertCreated()
        ->assertJsonPath('data.room', 'hall')
        ->assertJsonPath('data.body', 'السلام عليكم')
        ->assertJsonPath('data.author_name', 'زيد')
        ->assertJsonPath('data.mine', true)
        ->assertJsonPath('data.from_staff', false);
    ($this->say)($this->admin, ['room' => 'hall', 'body' => 'وعليكم السلام'])->assertCreated()
        ->assertJsonPath('data.from_staff', true);

    $rows = ($this->read)($this->ali, '?room=hall')->assertOk()->json('data');
    expect(array_column($rows, 'body'))->toBe(['السلام عليكم', 'وعليكم السلام'])
        ->and(array_column($rows, 'mine'))->toBe([false, false])
        ->and($rows[0])->not->toHaveKey('author_user_id')
        ->and($rows[0]['author_id'])->toBeNull();
    expect(($this->read)($this->admin, '?room=hall')->json('data.0.author_id'))->toBe($this->zaid->id)
        ->and(($this->read)($this->admin, '?room=hall')->json('data.1.author_id'))->toBeNull();
});

it('keeps a direct conversation between the two of them: not in المجلس, not for a third, not for the admin', function () {
    ($this->say)($this->ali, ['room' => 'direct', 'with' => $this->omar->id, 'body' => 'سرّ بيننا'])->assertCreated()
        ->assertJsonPath('data.room', 'direct')
        ->assertJsonPath('data.peer_id', $this->omar->id);
    ($this->say)($this->omar, ['room' => 'direct', 'with' => $this->ali->id, 'body' => 'نعم'])->assertCreated()
        ->assertJsonPath('data.peer_id', $this->ali->id);

    expect(array_column(($this->read)($this->omar, "?room=direct&with={$this->ali->id}")->json('data'), 'body'))
        ->toBe(['سرّ بيننا', 'نعم']);
    foreach ([$this->ali, $this->omar, $this->zaid, $this->admin] as $u) {
        expect(($this->read)($u, '?room=hall')->json('data'))->toBe([]);
    }
    // A third reads nothing of it, whichever side he names.
    expect(($this->read)($this->zaid, "?room=direct&with={$this->ali->id}")->json('data'))->toBe([]);
    ($this->read)($this->admin, "?room=direct&with={$this->ali->id}")->assertStatus(403);
    expect($this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/chat/direct')->json('data'))->toBe([]);

    $id = ChatMessage::query()->first()->id;
    $this->actingAs($this->admin, 'sanctum')->getJson("/api/v1/chat/messages/{$id}/voice")->assertNotFound();
    $this->actingAs($this->zaid, 'sanctum')->deleteJson("/api/v1/chat/messages/{$id}")->assertNotFound();
    $this->actingAs($this->admin, 'sanctum')->deleteJson("/api/v1/chat/messages/{$id}")->assertNotFound();
    $this->actingAs($this->admin, 'sanctum')->deleteJson('/api/v1/chat/board')->assertOk()->assertJsonPath('deleted', 0);
    expect(ChatMessage::query()->count())->toBe(2);

    $threads = $this->actingAs($this->ali, 'sanctum')->getJson('/api/v1/chat/direct')->json('data');
    expect($threads)->toHaveCount(1)
        ->and($threads[0])->toMatchArray(['user_id' => $this->omar->id, 'name' => 'عمر', 'messages' => 2, 'last_body' => 'نعم', 'last_mine' => false]);
});

it('opens a thread between a subscriber and the administration that only they read', function () {
    ($this->say)($this->ali, ['room' => 'board', 'body' => 'عندي سؤال'])->assertCreated()
        ->assertJsonPath('data.room', 'board')
        ->assertJsonPath('data.thread_user_id', $this->ali->id)
        ->assertJsonPath('data.thread_name', 'علي');
    ($this->say)($this->admin, ['room' => 'board', 'with' => $this->ali->id, 'body' => 'تفضل'])->assertCreated()
        ->assertJsonPath('data.from_staff', true);

    expect(array_column(($this->read)($this->ali, '?room=board')->json('data'), 'body'))->toBe(['عندي سؤال', 'تفضل'])
        ->and(($this->read)($this->omar, '?room=board')->json('data'))->toBe([])
        ->and(($this->read)($this->ali, '?room=hall')->json('data'))->toBe([]);
    ($this->read)($this->omar, "?room=board&with={$this->ali->id}")->assertForbidden();
    ($this->say)($this->omar, ['room' => 'board', 'with' => $this->ali->id, 'body' => 'x'])->assertForbidden();

    $inbox = $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/chat/board')->json('data');
    expect($inbox)->toHaveCount(1)
        ->and($inbox[0])->toMatchArray(['user_id' => $this->ali->id, 'name' => 'علي', 'messages' => 2, 'last_body' => 'تفضل', 'last_from_staff' => true]);
    expect($this->actingAs($this->omar, 'sanctum')->getJson('/api/v1/chat/board')->json('data'))->toBe([]);
});

it('refuses what the rules refuse, with the same words', function () {
    ($this->say)($this->ali, ['room' => 'hall', 'body' => '   '])->assertStatus(422)->assertJsonPath('message', 'الرسالة فارغة.');
    ($this->say)($this->ali, ['room' => 'hall', 'body' => str_repeat('ب', 1001)])->assertStatus(422)->assertJsonPath('message', 'الرسالة أطول من 1000 حرف.');
    ($this->say)($this->ali, ['room' => 'hall', 'body' => str_repeat('ب', 1000)])->assertCreated();
    ($this->say)($this->ali, ['room' => 'direct', 'with' => $this->ali->id, 'body' => 'x'])->assertStatus(422)->assertJsonPath('message', 'لا يمكنك مراسلة نفسك.');
    ($this->say)($this->ali, ['room' => 'direct', 'with' => 99999, 'body' => 'x'])->assertStatus(422)->assertJsonPath('message', 'الحساب غير موجود.');
    ($this->say)($this->ali, ['room' => 'direct', 'with' => $this->admin->id, 'body' => 'x'])->assertStatus(422)->assertJsonPath('message', 'المحادثة الثنائية بين المشتركين وحدهم.');
    ($this->say)($this->admin, ['room' => 'direct', 'with' => $this->ali->id, 'body' => 'x'])->assertStatus(403)->assertJsonPath('message', 'المحادثة الثنائية بين المشتركين وحدهم.');
    ($this->say)($this->admin, ['room' => 'board', 'body' => 'x'])->assertStatus(422)->assertJsonPath('message', 'الحساب غير موجود.');

    $this->omar->update(['is_active' => false]);
    ($this->say)($this->ali, ['room' => 'direct', 'with' => $this->omar->id, 'body' => 'x'])->assertStatus(422)->assertJsonPath('message', 'الحساب غير موجود.');
    expect(array_column($this->actingAs($this->ali, 'sanctum')->getJson('/api/v1/chat/peers')->json('data'), 'name'))->toBe(['زيد']);
});

it('stops a flood at 20 messages a minute', function () {
    for ($i = 0; $i < 20; $i++) {
        ($this->say)($this->ali, ['room' => 'hall', 'body' => "رسالة $i"])->assertCreated();
    }
    ($this->say)($this->ali, ['room' => 'hall', 'body' => 'زيادة'])->assertStatus(429)
        ->assertJsonPath('message', 'أرسلت رسائل كثيرة في وقت قصير، انتظر قليلاً.');
    $this->travel(61)->seconds();
    ($this->say)($this->ali, ['room' => 'hall', 'body' => 'بعد دقيقة'])->assertCreated();
});

it('lets the author delete his message and the admin any message but a direct one, leaving its place', function () {
    $mine = ($this->say)($this->ali, ['room' => 'hall', 'body' => 'خطأ'])->json('data.id');
    $omars = ($this->say)($this->omar, ['room' => 'hall', 'body' => 'رأي'])->json('data.id');

    $this->actingAs($this->ali, 'sanctum')->deleteJson("/api/v1/chat/messages/{$omars}")->assertForbidden()
        ->assertJsonPath('message', 'لا يمكنك حذف رسالة غيرك.');
    $this->actingAs($this->ali, 'sanctum')->deleteJson("/api/v1/chat/messages/{$mine}")->assertOk()
        ->assertJsonPath('data.deleted', true)->assertJsonPath('data.body', '');
    $this->actingAs($this->admin, 'sanctum')->deleteJson("/api/v1/chat/messages/{$omars}")->assertOk();
    $this->actingAs($this->admin, 'sanctum')->deleteJson('/api/v1/chat/messages/99999')->assertNotFound()
        ->assertJsonPath('message', 'العنصر غير موجود.');

    $rows = ($this->read)($this->zaid, '?room=hall')->json('data');
    expect(array_column($rows, 'deleted'))->toBe([true, true])
        ->and(array_column($rows, 'body'))->toBe(['', '']);
    expect(ChatMessage::query()->find($mine)->body)->toBe('')
        ->and(AuditLog::query()->where('action', 'chat.deleted')->count())->toBe(2);
});

it('deletes many all or nothing', function () {
    $a = ($this->say)($this->ali, ['room' => 'hall', 'body' => 'أ'])->json('data.id');
    $b = ($this->say)($this->ali, ['room' => 'hall', 'body' => 'ب'])->json('data.id');
    $c = ($this->say)($this->omar, ['room' => 'hall', 'body' => 'ج'])->json('data.id');

    $this->actingAs($this->ali, 'sanctum')->postJson('/api/v1/chat/messages/delete', ['ids' => [$a, $b, $c]])->assertForbidden();
    expect(ChatMessage::query()->whereNotNull('deleted_at')->count())->toBe(0);

    $this->actingAs($this->ali, 'sanctum')->postJson('/api/v1/chat/messages/delete', ['ids' => [$a, $b]])->assertOk()->assertJsonPath('deleted', 2);
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/chat/messages/delete', ['ids' => [$a, $c]])->assertOk()->assertJsonPath('deleted', 1);
});

it('clears board threads for good, admin only, and never المجلس or a direct conversation', function () {
    ($this->say)($this->ali, ['room' => 'board', 'body' => 'أ'])->assertCreated();
    ($this->say)($this->omar, ['room' => 'board', 'body' => 'ب'])->assertCreated();
    ($this->say)($this->ali, ['room' => 'hall', 'body' => 'مجلس'])->assertCreated();
    ($this->say)($this->ali, ['room' => 'direct', 'with' => $this->omar->id, 'body' => 'خاص'])->assertCreated();

    $this->actingAs($this->ali, 'sanctum')->deleteJson("/api/v1/chat/board/{$this->ali->id}")->assertForbidden()
        ->assertJsonPath('message', 'مسح المحادثات متاح للإدارة العليا فقط.');
    $this->actingAs($this->admin, 'sanctum')->deleteJson("/api/v1/chat/board/{$this->ali->id}")->assertOk()->assertJsonPath('deleted', 1);
    expect(ChatMessage::query()->where('thread_user_id', $this->omar->id)->count())->toBe(1);
    $this->actingAs($this->admin, 'sanctum')->deleteJson('/api/v1/chat/board')->assertOk()->assertJsonPath('deleted', 1);

    expect(ChatMessage::query()->pluck('body')->sort()->values()->all())->toBe(['خاص', 'مجلس']);
});

it('sends a recording with the message, plays it to those who read the room, and removes it with the message', function () {
    $sent = ($this->say)($this->ali, [
        'room' => 'hall',
        'voice' => ($this->clip)('android', 'clip.m4a'),
        'voice_ms' => 4200,
    ])->assertCreated()->assertJsonPath('data.has_voice', true)->assertJsonPath('data.voice_ms', 4200)->json('data');
    $path = ChatMessage::query()->find($sent['id'])->voice_path;
    expect($path)->toStartWith("chat/{$this->ali->id}/")->toEndWith('.m4a');
    Storage::disk('narrations')->assertExists($path);

    $this->actingAs($this->omar, 'sanctum')->get("/api/v1/chat/messages/{$sent['id']}/voice")->assertOk()
        ->assertHeader('X-Content-Type-Options', 'nosniff');
    $url = $this->actingAs($this->omar, 'sanctum')->getJson("/api/v1/chat/messages/{$sent['id']}/voice-url")->json('url');
    expect($url)->toContain('signature=');
    $this->get($url)->assertOk();

    // The browser version records WebM; anything else is refused whatever its name.
    $web = ($this->say)($this->omar, ['room' => 'hall', 'voice' => ($this->clip)('chrome', 'voice.webm'), 'voice_ms' => 1500])
        ->assertCreated()->json('data.id');
    ($this->say)($this->ali, ['room' => 'hall', 'voice' => ($this->clip)('page', 'clip.m4a'), 'voice_ms' => 1500])
        ->assertStatus(422)->assertJsonPath('errors.voice.0', 'نوع ملف المقطع غير مدعوم.');
    $this->actingAs($this->omar, 'sanctum')->deleteJson("/api/v1/chat/messages/{$web}")->assertOk();

    ($this->say)($this->ali, ['room' => 'hall', 'voice' => UploadedFile::fake()->create('c.m4a', 4, 'audio/mp4'), 'voice_ms' => 60001])
        ->assertStatus(422)->assertJsonPath('message', 'مدة المقطع غير مقبولة.');
    ($this->say)($this->ali, ['room' => 'hall', 'voice' => UploadedFile::fake()->create('c.m4a', 4, 'audio/mp4')])
        ->assertStatus(422);
    expect(Storage::disk('narrations')->allFiles('chat'))->toHaveCount(1);

    $this->actingAs($this->ali, 'sanctum')->deleteJson("/api/v1/chat/messages/{$sent['id']}")->assertOk()
        ->assertJsonPath('data.has_voice', false)->assertJsonPath('data.voice_ms', null);
    Storage::disk('narrations')->assertMissing($path);
    $this->actingAs($this->omar, 'sanctum')->get("/api/v1/chat/messages/{$sent['id']}/voice")->assertNotFound();
});

it('reads a room from a cursor, so polling brings only the new and the changed', function () {
    $ids = [];
    foreach (['أ', 'ب', 'ج'] as $w) {
        $ids[] = ($this->say)($this->ali, ['room' => 'hall', 'body' => $w])->json('data.id');
    }
    expect(array_column(($this->read)($this->omar, "?room=hall&from={$ids[1]}")->json('data'), 'body'))->toBe(['ب', 'ج'])
        ->and(($this->read)($this->omar, '?room=hall&from='.($ids[2] + 1))->json('data'))->toBe([]);
});

it('counts what waits for him against the marks his device keeps, never his own or a deleted one', function () {
    $h1 = ($this->say)($this->omar, ['room' => 'hall', 'body' => '1'])->json('data.id');
    ($this->say)($this->ali, ['room' => 'hall', 'body' => 'لي'])->assertCreated();
    $h2 = ($this->say)($this->zaid, ['room' => 'hall', 'body' => '2'])->json('data.id');
    ($this->say)($this->omar, ['room' => 'direct', 'with' => $this->ali->id, 'body' => 'خاص'])->assertCreated();
    ($this->say)($this->admin, ['room' => 'board', 'with' => $this->ali->id, 'body' => 'من الإدارة'])->assertCreated();
    ($this->say)($this->admin, ['room' => 'board', 'with' => $this->omar->id, 'body' => 'لعمر'])->assertCreated();
    $gone = ($this->say)($this->zaid, ['room' => 'hall', 'body' => 'محذوفة'])->json('data.id');
    $this->actingAs($this->zaid, 'sanctum')->deleteJson("/api/v1/chat/messages/{$gone}")->assertOk();

    $u = $this->actingAs($this->ali, 'sanctum')->getJson("/api/v1/chat/unread?read={$h1}&hall={$h1}&direct={$this->omar->id}:0")->assertOk();
    $u->assertJsonPath('count', 3)
        ->assertJsonPath('hall', 1)
        ->assertJsonPath("board.{$this->ali->id}", 1)
        ->assertJsonPath("direct.{$this->omar->id}", 1)
        ->assertJsonPath('newest.body', 'من الإدارة')
        ->assertJsonPath('newest_id', $gone);
    expect($u->json('board'))->toHaveCount(1);

    $this->actingAs($this->ali, 'sanctum')->getJson("/api/v1/chat/unread?read={$gone}&hall={$h2}")
        ->assertJsonPath('count', 0)->assertJsonPath('hall', 0)->assertJsonPath('newest', null);

    $staff = $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/chat/unread?board='.$this->ali->id.':0')->json();
    expect($staff['board'])->toBe([])
        ->and($staff['direct'])->toBe([])
        ->and($staff['count'])->toBe(3);
});

it('counts a thread never opened even when another thread was read past it', function () {
    $old = ($this->say)($this->omar, ['room' => 'board', 'body' => 'قديمة'])->json('data.id');
    $new = ($this->say)($this->ali, ['room' => 'board', 'body' => 'جديدة'])->json('data.id');
    expect($new)->toBeGreaterThan($old);

    $this->actingAs($this->admin, 'sanctum')->getJson("/api/v1/chat/unread?board={$this->ali->id}:{$new}")
        ->assertJsonPath("board.{$this->omar->id}", 1)
        ->assertJsonMissingPath("board.{$this->ali->id}");

    $d1 = ($this->say)($this->zaid, ['room' => 'direct', 'with' => $this->ali->id, 'body' => 'من زيد'])->json('data.id');
    $d2 = ($this->say)($this->omar, ['room' => 'direct', 'with' => $this->ali->id, 'body' => 'من عمر'])->json('data.id');
    $this->actingAs($this->ali, 'sanctum')->getJson("/api/v1/chat/unread?direct={$this->omar->id}:{$d2}")
        ->assertJsonPath("direct.{$this->zaid->id}", 1)
        ->assertJsonMissingPath("direct.{$this->omar->id}");
    expect($d2)->toBeGreaterThan($d1);
});

it('sends a message once when the answer was lost and it is sent again with its key', function () {
    $key = (string) Str::uuid();
    $first = ($this->say)($this->ali, ['room' => 'hall', 'body' => 'مرة واحدة'], [Idempotency::HEADER => $key])->assertCreated()->json('data.id');
    ($this->say)($this->ali, ['room' => 'hall', 'body' => 'مرة واحدة'], [Idempotency::HEADER => $key])->assertCreated()
        ->assertHeader(Idempotency::REPLAYED, 'true')->assertJsonPath('data.id', $first);
    expect(ChatMessage::query()->count())->toBe(1);
});

it('keeps no words of a deleted or cleared message in the saved answers of its write', function () {
    $hallKey = (string) Str::uuid();
    $hall = ($this->say)($this->ali, ['room' => 'hall', 'body' => 'كلمات تُمحى'], [Idempotency::HEADER => $hallKey])->json('data.id');
    $boardKey = (string) Str::uuid();
    ($this->say)($this->omar, ['room' => 'board', 'body' => 'سر للإدارة'], [Idempotency::HEADER => $boardKey])->assertCreated();
    $kept = (string) Str::uuid();
    ($this->say)($this->zaid, ['room' => 'hall', 'body' => 'باقية'], [Idempotency::HEADER => $kept])->assertCreated();

    $this->actingAs($this->ali, 'sanctum')->deleteJson("/api/v1/chat/messages/{$hall}")->assertOk();
    $this->actingAs($this->admin, 'sanctum')->deleteJson('/api/v1/chat/board')->assertOk()->assertJsonPath('deleted', 1);

    ($this->say)($this->ali, ['room' => 'hall', 'body' => 'كلمات تُمحى'], [Idempotency::HEADER => $hallKey])
        ->assertHeader(Idempotency::REPLAYED, 'true')
        ->assertJsonPath('data.id', $hall)->assertJsonPath('data.body', '')->assertJsonPath('data.deleted', true);
    ($this->say)($this->omar, ['room' => 'board', 'body' => 'سر للإدارة'], [Idempotency::HEADER => $boardKey])
        ->assertHeader(Idempotency::REPLAYED, 'true')->assertJsonPath('data.body', '');
    ($this->say)($this->zaid, ['room' => 'hall', 'body' => 'باقية'], [Idempotency::HEADER => $kept])
        ->assertJsonPath('data.body', 'باقية');

    // Several at once, in one request.
    $keys = [(string) Str::uuid(), (string) Str::uuid()];
    $two = [];
    foreach ($keys as $i => $k) {
        $two[] = ($this->say)($this->ali, ['room' => 'hall', 'body' => "معاً {$i}"], [Idempotency::HEADER => $k])->json('data.id');
    }
    $this->actingAs($this->ali, 'sanctum')->postJson('/api/v1/chat/messages/delete', ['ids' => $two])->assertOk()->assertJsonPath('deleted', 2);
    foreach ($keys as $i => $k) {
        ($this->say)($this->ali, ['room' => 'hall', 'body' => "معاً {$i}"], [Idempotency::HEADER => $k])
            ->assertJsonPath('data.id', $two[$i])->assertJsonPath('data.body', '');
    }

    $saved = DB::table('idempotency_keys')->pluck('body')->map(fn ($b) => json_decode((string) $b, true));
    expect($saved->pluck('data.body')->filter()->values()->all())->toBe(['باقية']);
});

it('never touches the tree version', function () {
    $before = app(TreeVersion::class)->current();
    ($this->say)($this->ali, ['room' => 'hall', 'body' => 'x'])->assertCreated();
    expect(app(TreeVersion::class)->current())->toBe($before);
});
