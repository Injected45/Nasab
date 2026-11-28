<?php

use App\Models\Person;
use App\Models\User;
use App\Services\PersonPermissions;
use Database\Seeders\DevFamilySeeder;

beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->perms = app(PersonPermissions::class);
    $this->admin = User::factory()->admin()->create();
    $this->supervisor = User::factory()->supervisor(4)->create();
    $this->member = User::factory()->member()->create();
});

it('lets the super admin edit anything directly, locked included', function () {
    $d = $this->perms->canModify($this->admin, Person::find(1));
    expect($d->ok)->toBeTrue()->and($d->direct)->toBeTrue();
});

it('refuses locked ancestors to non-admins with the app reason', function () {
    $d = $this->perms->canModify($this->supervisor, Person::find(4));
    expect($d->ok)->toBeFalse()
        ->and($d->reason)->toBe('الأصل التاريخي مقفل للإدارة العليا فقط.')
        ->and($this->perms->canModify($this->member, Person::find(3))->ok)->toBeFalse();
});

it('scopes the supervisor to their branch', function () {
    expect($this->perms->canModify($this->supervisor, Person::find(7))->direct)->toBeTrue();
    $out = $this->perms->canModify($this->supervisor, Person::find(9));
    expect($out->ok)->toBeFalse()
        ->and($out->reason)->toBe('خارج نطاق الفرع المخصص لك (فرع سالم فقط).');
});

it('uses the branch stored on the user, not a fixed id', function () {
    $mukhtarSupervisor = User::factory()->supervisor(5)->create();
    expect($this->perms->canModify($mukhtarSupervisor, Person::find(9))->direct)->toBeTrue()
        ->and($this->perms->canModify($mukhtarSupervisor, Person::find(7))->reason)
        ->toBe('خارج نطاق الفرع المخصص لك (فرع مختار فقط).');
});

it('refuses a supervisor without a branch', function () {
    $u = User::factory()->create(['role' => 'branch_supervisor', 'branch_root_person_id' => null]);
    expect($this->perms->canModify($u, Person::find(7))->ok)->toBeFalse();
});

it('lets members propose but not edit directly', function () {
    $d = $this->perms->canModify($this->member, Person::find(9));
    expect($d->ok)->toBeTrue()->and($d->direct)->toBeFalse();
});

it('lets a supervisor add children under locked Salim but not outside the branch', function () {
    expect($this->perms->canAddChild($this->supervisor, Person::find(4))->direct)->toBeTrue()
        ->and($this->perms->canAddChild($this->supervisor, Person::find(5))->ok)->toBeFalse()
        ->and($this->perms->canAddChild($this->member, Person::find(4))->direct)->toBeFalse();
});

it('refuses a supervisor moving someone out of their branch', function () {
    $d = $this->perms->canReparent($this->supervisor, Person::find(7), 9);
    expect($d->ok)->toBeFalse()
        ->and($d->reason)->toBe('خارج نطاق الفرع المخصص لك (فرع سالم فقط).')
        ->and($this->perms->canReparent($this->supervisor, Person::find(7), 6)->ok)->toBeTrue();
});
