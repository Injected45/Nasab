<?php

use App\Models\Marriage;
use App\Models\Person;
use App\Models\Setting;
use Database\Seeders\DevFamilySeeder;

beforeEach(fn () => $this->seed(DevFamilySeeder::class));

it('seeds the prototype family', function () {
    expect(Person::count())->toBe(10)
        ->and(Marriage::count())->toBe(4)
        ->and(\App\Models\Event::count())->toBe(3)
        ->and(Setting::get('hide_sensitive_for_members'))->toBeTrue();
});

it('links fathers and marriages', function () {
    expect(Person::find(7)->father->first_name)->toBe('عبدالله')
        ->and(Person::find(3)->marriages->pluck('id')->all())->toBe([101, 102])
        ->and(Person::find(4)->marriage->wife_name)->toBe('البطن الأول — أم سالم')
        ->and(Person::find(3)->children->pluck('id')->sort()->values()->all())->toBe([4, 5, 10]);
});

it('stores BCE years as signed integers', function () {
    expect(Person::find(2)->birth_year)->toBe(-120);
});

it('casts enums', function () {
    expect(Person::find(3)->verification)->toBe(\App\Enums\Verification::OralTradition)
        ->and(Marriage::find(102)->origin_type)->toBe(\App\Enums\OriginType::Outside);
});

it('round-trips utf8mb4 text byte-identical', function () {
    $text = 'مُحَمَّد 🌳 ـــ';
    $p = Person::create(['first_name' => $text, 'father_id' => 7]);
    expect(Person::find($p->id)->first_name)->toBe($text);
});

it('soft deletes persons', function () {
    Person::find(10)->delete();
    expect(Person::find(10))->toBeNull()
        ->and(Person::withTrashed()->find(10))->not->toBeNull();
});
