<?php

use App\Models\User;
use App\Support\Phone;
use Database\Seeders\DevFamilySeeder;
use Illuminate\Http\Client\Request as Sent;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;

/*
 * Owner, 2026-12-21: sign-in by phone and a code sent by WhatsApp from the
 * company number, as in the Rehala agent app; only a phone the super admin
 * registered gets one. The gateway is faked: no message leaves a test.
 */
beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    config(['services.whatsapp' => ['url' => 'https://gateway.test', 'token' => 'secret-token', 'session' => 'company']]);
    $this->user = User::factory()->create(['phone' => '+218925550001', 'role' => 'viewer', 'linked_person_id' => 7]);
    Http::fake([
        'gateway.test/api/sessions/company/contacts/check/*' => Http::response(['exists' => true]),
        'gateway.test/api/sessions/company/messages/send-text' => Http::response(['ok' => true]),
    ]);
});

/** The code in the last message the gateway was asked to send. */
function sentCode(): string
{
    $sent = collect(Http::recorded())->map(fn ($pair) => $pair[0])
        ->filter(fn (Sent $r) => str_ends_with($r->url(), '/messages/send-text'))->last();
    preg_match('/\d{6}/', $sent['text'], $m);

    return $m[0];
}

function verify(string $code, string $phone = '0925550001')
{
    return test()->postJson('/api/v1/auth/verify', ['phone' => $phone, 'code' => $code, 'device_name' => 'phone']);
}

it('sends a code by WhatsApp and opens a session with it', function () {
    $this->postJson('/api/v1/auth/code', ['phone' => '٠٩٢٥٥٥٠٠٠١'])
        ->assertOk()
        ->assertJsonPath('masked_phone', '092••••001')
        ->assertJsonPath('expires_in', 120)
        ->assertJsonPath('digits', 6);
    Http::assertSent(fn (Sent $r) => str_ends_with($r->url(), '/messages/send-text')
        && $r['chatId'] === '218925550001@c.us'
        && $r->hasHeader('X-API-Key', 'secret-token')
        && str_contains($r['text'], 'نسب برعاص'));
    expect(DB::table('login_codes')->value('code_hash'))->not->toContain(sentCode());

    verify(sentCode())->assertOk()
        ->assertJsonStructure(['token', 'user' => ['id', 'role', 'view_scope']])
        ->assertJsonPath('user.id', $this->user->id);
    expect($this->user->fresh()->last_login_at)->not->toBeNull();
    // Once only.
    verify(sentCode())->assertStatus(422)->assertJsonPath('message', 'انتهت صلاحية الرمز. اطلب رمزاً جديداً.');
});

it('keeps the first sign-in: the account was activated then', function () {
    expect($this->user->first_login_at)->toBeNull();
    $this->travelTo(now()->subDays(3));
    $this->postJson('/api/v1/auth/code', ['phone' => '0925550001'])->assertOk();
    verify(sentCode())->assertOk();
    $first = $this->user->fresh()->first_login_at;
    $this->travelBack();
    $this->postJson('/api/v1/auth/code', ['phone' => '0925550001'])->assertOk();
    verify(sentCode())->assertOk();
    $user = $this->user->fresh();
    expect($user->first_login_at->equalTo($first))->toBeTrue()
        ->and($user->last_login_at->gt($first))->toBeTrue();
});

it('refuses a phone that is not registered, and sends it nothing', function () {
    $this->postJson('/api/v1/auth/code', ['phone' => '0925559999'])
        ->assertStatus(422)->assertJsonPath('message', 'هذا الرقم غير مسجل في التطبيق. تواصل مع إدارة التطبيق لتسجيلك.');
    $this->postJson('/api/v1/auth/code', ['phone' => '12'])->assertStatus(422)->assertJsonPath('message', 'رقم الهاتف غير صالح.');
    $this->user->update(['is_active' => false]);
    $this->postJson('/api/v1/auth/code', ['phone' => '0925550001'])->assertStatus(403)->assertJsonPath('message', 'الحساب موقوف.');
    Http::assertNothingSent();
});

it('stops the account after three wrong codes, longer each time', function () {
    $this->postJson('/api/v1/auth/code', ['phone' => '0925550001'])->assertOk();
    $wrong = sentCode() === '111111' ? '222222' : '111111';
    verify($wrong)->assertStatus(422)->assertJsonPath('message', 'رمز التحقق غير صحيح. بقيت لك محاولتان.');
    verify($wrong)->assertStatus(422)->assertJsonPath('message', 'رمز التحقق غير صحيح. بقيت لك محاولة واحدة.');
    verify($wrong)->assertStatus(429)->assertJsonPath('message', 'تم إيقاف المحاولات مؤقتاً بعد 3 محاولات خاطئة. حاول بعد 5 دقائق.');
    // The right code does not open it now, and no new code is sent meanwhile.
    verify(sentCode())->assertStatus(429);
    $this->postJson('/api/v1/auth/code', ['phone' => '0925550001'])->assertStatus(429);

    $this->travel(6)->minutes();
    $this->postJson('/api/v1/auth/code', ['phone' => '0925550001'])->assertOk();
    foreach (range(1, 3) as $_) {
        verify($wrong);
    }
    verify(sentCode())->assertStatus(429)->assertJsonPath('message', 'تم إيقاف المحاولات مؤقتاً بعد 3 محاولات خاطئة. حاول بعد 15 دقيقة.');
});

it('lets a code expire after two minutes', function () {
    $this->postJson('/api/v1/auth/code', ['phone' => '0925550001'])->assertOk();
    $this->travel(121)->seconds();
    verify(sentCode())->assertStatus(422)->assertJsonPath('message', 'انتهت صلاحية الرمز. اطلب رمزاً جديداً.');
});

it('sends at most five codes in ten minutes, and a new code ends the old one', function () {
    foreach (range(1, 5) as $_) {
        $this->postJson('/api/v1/auth/code', ['phone' => '0925550001'])->assertOk();
    }
    $this->postJson('/api/v1/auth/code', ['phone' => '0925550001'])->assertStatus(429)
        ->assertJsonPath('message', 'محاولات كثيرة. أعد المحاولة بعد عشر دقائق.');
    expect(DB::table('login_codes')->where('expires_at', '>', now())->count())->toBe(1);
});

it('says so when WhatsApp cannot take the code, and does not count it', function () {
    Http::swap(new \Illuminate\Http\Client\Factory);
    Http::fake(['*' => Http::response(['exists' => false])]);
    $this->postJson('/api/v1/auth/code', ['phone' => '0925550001'])
        ->assertStatus(422)->assertJsonPath('message', 'هذا الرقم غير مسجل على واتساب.');
    expect(DB::table('login_codes')->count())->toBe(0);

    config(['services.whatsapp.token' => null]);
    $this->postJson('/api/v1/auth/code', ['phone' => '0925550001'])
        ->assertStatus(503)->assertJsonPath('message', 'خدمة واتساب غير مهيأة على الخادم. تواصل مع إدارة التطبيق.');
});

it('prints a code on the server for when WhatsApp is down', function () {
    $this->artisan('nasab:login-code', ['phone' => '0925550001'])->assertSuccessful();
    $code = DB::table('login_codes')->latest('id')->first();
    expect(now()->diffInSeconds($code->expires_at))->toBeGreaterThan(590);
    Http::assertNothingSent();
});

it('keeps every phone in one form', function (string $typed, ?string $kept) {
    expect(Phone::normalize($typed))->toBe($kept);
})->with([
    ['0925550123', '+218925550123'],
    ['925550123', '+218925550123'],
    ['218925550123', '+218925550123'],
    ['00218925550123', '+218925550123'],
    ['+218 92-555-0123', '+218925550123'],
    ['٠٩٢٥٥٥٠١٢٣', '+218925550123'],
    ['+447911123456', '+447911123456'],
    ['+21892552223', null],
    ['0225522234', null],
    ['abc', null],
]);
