<?php

use App\Models\Person;
use App\Models\User;
use Database\Seeders\DevFamilySeeder;

beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->admin = User::factory()->admin()->create();
    $this->member = User::factory()->member()->create();
});

it('shows the full card with permissions', function () {
    $this->actingAs($this->member, 'sanctum')->getJson('/api/v1/persons/9')
        ->assertOk()
        ->assertJsonPath('first_name', 'خالد')
        ->assertJsonPath('bio', 'عضو نشط في توثيق فرع طرابلس.')
        ->assertJsonPath('can.update', true)
        ->assertJsonPath('can.direct', false)
        ->assertJsonPath('can.reason', null);
});

it('explains why a locked person cannot be edited', function () {
    $this->actingAs($this->member, 'sanctum')->getJson('/api/v1/persons/4')
        ->assertJsonPath('can.update', false)
        ->assertJsonPath('can.reason', 'الأصل التاريخي مقفل للإدارة العليا فقط.');
});

it('reports merged records as gone', function () {
    Person::find(10)->delete();
    $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/persons/10')
        ->assertStatus(404)
        ->assertJsonPath('message', 'هذا السجل لم يعد موجوداً (ربما تم دمجه).');
});

it('searches across Arabic spelling variants', function () {
    $ids = collect($this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/persons/search?q=ابراهيم')->json('data'))->pluck('id');
    // 8 by name, 9 by nickname «بن إبراهيم».
    expect($ids->all())->toBe([8, 9]);
});

it('searches nicknames and places', function () {
    $ids = fn ($q, $u) => collect($this->actingAs($u, 'sanctum')->getJson('/api/v1/persons/search?q='.urlencode($q))->json('data'))->pluck('id')->all();

    expect($ids('شيخ', $this->admin))->toBe([5])
        ->and($ids('طرابلس', $this->admin))->toBe([8, 9])
        // Members cannot locate living people by place while hiding is on.
        ->and($ids('طرابلس', $this->member))->toBe([]);
});

it('returns nothing for a blank query', function () {
    $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/persons/search?q=%20')
        ->assertOk()->assertJsonPath('data', []);
});
