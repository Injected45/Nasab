<?php

use App\Models\Person;
use App\Services\LineageService;
use Database\Seeders\DevFamilySeeder;
use Illuminate\Support\Facades\DB;

beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    $this->lineage = app(LineageService::class);
});

it('walks ancestors self first up to the root', function () {
    expect($this->lineage->ancestorIds(7))->toBe([7, 6, 4, 3, 2, 1])
        ->and($this->lineage->ancestorIds(999))->toBe([]);
});

it('answers isUnder like the app', function () {
    expect($this->lineage->isUnder(7, 4))->toBeTrue()
        ->and($this->lineage->isUnder(4, 4))->toBeTrue()
        ->and($this->lineage->isUnder(9, 4))->toBeFalse();
});

it('terminates on cyclic data', function () {
    DB::table('persons')->where('id', 1)->update(['father_id' => 2]);
    expect($this->lineage->ancestorIds(1))->toBe([1, 2]);
});

it('detects cycles before they are written', function () {
    expect($this->lineage->wouldCreateCycle(4, 7))->toBeTrue()
        ->and($this->lineage->wouldCreateCycle(4, 4))->toBeTrue()
        ->and($this->lineage->wouldCreateCycle(9, 6))->toBeFalse()
        ->and($this->lineage->wouldCreateCycle(9, null))->toBeFalse();
});

it('ignores soft-deleted persons in the chain', function () {
    Person::find(10)->delete();
    expect($this->lineage->ancestorIds(10))->toBe([]);
});

it('fills normalized names on save', function () {
    $p = Person::create(['first_name' => 'إبراهيم', 'nickname' => 'أبو خليل', 'father_id' => 7]);
    expect($p->fresh()->first_name_normalized)->toBe('ابراهيم')
        ->and($p->fresh()->nickname_normalized)->toBe('ابو خليل');
});
