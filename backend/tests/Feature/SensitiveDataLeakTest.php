<?php

use App\Http\Resources\PersonLiteResource;
use App\Http\Resources\PersonResource;
use App\Models\Person;
use App\Models\Setting;
use App\Models\User;
use App\Support\SensitiveFields;
use Database\Seeders\DevFamilySeeder;

/*
 * Review Focus 1: a member must never receive a living person's phone or
 * current place while hiding is on. Each endpoint task adds its GET here.
 */
beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->member = User::factory()->member()->create();
    $this->supervisor = User::factory()->supervisor(4)->create();
});

function render(\Illuminate\Http\Resources\Json\JsonResource $r, User $u): array
{
    $request = \Illuminate\Http\Request::create('/');
    $request->setUserResolver(fn () => $u);

    return $r->toArray($request);
}

it('decides visibility from role and setting', function () {
    expect(SensitiveFields::visibleTo($this->member))->toBeFalse()
        ->and(SensitiveFields::visibleTo($this->supervisor))->toBeTrue();
    Setting::put('hide_sensitive_for_members', false);
    expect(SensitiveFields::visibleTo($this->member))->toBeFalse(); // memoized per request
    SensitiveFields::flush();
    expect(SensitiveFields::visibleTo($this->member))->toBeTrue();
});

it('masks phone and living current place in the full resource for members', function () {
    $out = render(new PersonResource(Person::find(6)), $this->member);
    expect($out['phone'])->toBeNull()
        ->and($out['current_place'])->toBeNull()
        ->and($out['masked'])->toBe(['phone', 'national_id', 'current_place']);
});

it('keeps the place of the deceased visible', function () {
    $out = render(new PersonLiteResource(Person::find(4)), $this->member);
    expect($out['current_place'])->toBe('البيضاء')->and($out['masked'])->toBe([]);
});

it('never puts phone in the lite resource', function () {
    $out = render(new PersonLiteResource(Person::find(6)), $this->supervisor);
    expect($out)->not->toHaveKey('phone');
});

it('shows sensitive fields to supervisors', function () {
    $out = render(new PersonResource(Person::find(6)), $this->supervisor);
    expect($out['phone'])->toBe('+218-91-0000001')->and($out['masked'])->toBe([]);
});

it('does not leak through the snapshot or delta', function () {
    $this->actingAs($this->member, 'sanctum');
    foreach (['/api/v1/tree/snapshot', '/api/v1/tree/changes?since=0'] as $url) {
        $body = readable($this->getJson($url)->assertOk()->getContent());
        expect($body)->not->toContain('0000001')->and($body)->not->toContain('مصراتة');
    }
});

it('does not leak through what is kept for offline use', function () {
    // His own request holds what he typed himself, never the present values.
    $this->actingAs($this->member, 'sanctum')->putJson('/api/v1/persons/6', ['bio' => 'تعديل', 'version' => 1])->assertStatus(202);
    $body = readable($this->getJson('/api/v1/offline')->assertOk()->getContent());
    expect($body)->not->toContain('0000001')->and($body)->not->toContain('مصراتة')->and($body)->not->toContain('"private"');
});

it('does not leak through person detail or search', function () {
    $this->actingAs($this->member, 'sanctum');
    $this->getJson('/api/v1/persons/6')->assertOk()->assertJsonPath('phone', null)->assertJsonPath('masked', ['phone', 'national_id', 'current_place']);
    $body = readable($this->getJson('/api/v1/persons/search?q='.urlencode('عبد'))->assertOk()->getContent());
    expect($body)->not->toContain('0000001');

    Setting::put('hide_sensitive_for_members', false);
    SensitiveFields::flush();
    $this->getJson('/api/v1/persons/6')->assertJsonPath('phone', '+218-91-0000001');
});

it('does not leak through exports or the change-request list', function () {
    \Illuminate\Support\Facades\Storage::fake('exports');
    $this->actingAs($this->member, 'sanctum');
    foreach (['json', 'gedcom'] as $format) {
        $id = $this->postJson('/api/v1/exports', ['format' => $format])->json('id');
        $content = \Illuminate\Support\Facades\Storage::disk('exports')->get(\App\Models\Export::find($id)->path);
        expect($content)->not->toContain('0000001');
    }
    $this->putJson('/api/v1/persons/6', ['bio' => 'تعديل', 'version' => 1])->assertStatus(202);
    expect($this->getJson('/api/v1/change-requests')->getContent())->not->toContain('0000001');
});
