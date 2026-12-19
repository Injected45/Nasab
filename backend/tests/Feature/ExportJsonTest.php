<?php

use App\Models\Event;
use App\Models\Marriage;
use App\Models\Person;
use App\Services\FamilyImporter;
use Database\Seeders\DevFamilySeeder;
use Illuminate\Support\Facades\DB;

// Team data sharing: export the local DB to the seed file format, then any
// teammate's `migrate:fresh --seed` (or nasab:import-json) recreates it.

function snapshotRows(): array
{
    return [
        'persons' => Person::query()->orderBy('id')->get()
            ->map(fn ($p) => collect($p->getAttributes())->except(['created_at', 'updated_at', 'tree_version', 'version', 'created_by', 'updated_by'])->all())->all(),
        'marriages' => Marriage::query()->orderBy('id')->get()
            ->map(fn ($m) => collect($m->getAttributes())->except(['created_at', 'updated_at', 'tree_version', 'version'])->all())->all(),
        'events' => Event::query()->orderBy('id')->get(['type', 'title', 'details', 'event_date'])->toArray(),
    ];
}

it('exports the database and re-imports it identically', function () {
    // The real family file (the demo fixture is deliberately inconsistent:
    // person 6's batn belongs to another father, which import refuses).
    $real = json_decode(file_get_contents(database_path('data/prophet_family.json')), true);
    app(FamilyImporter::class)->import($real);
    Marriage::find(101)->update(['wife_info' => "الاسم الرباعي: فاطمة عمرو عائذ عمران\nالقبيلة: بنو مخزوم"]);
    Event::query()->create(['type' => 'gathering', 'title' => 'لقاء', 'event_date' => '2026-12-01']);
    Person::find(248)->delete(); // a leaf; deleted (merged) records are not exported
    $before = snapshotRows();

    $file = tempnam(sys_get_temp_dir(), 'fam').'.json';
    $this->artisan('nasab:export-json', ['path' => $file, '--include-private' => true])->assertSuccessful();

    // Wipe and re-import.
    DB::statement('SET FOREIGN_KEY_CHECKS=0');
    foreach (['events', 'marriages', 'persons'] as $t) {
        DB::table($t)->truncate();
    }
    DB::statement('SET FOREIGN_KEY_CHECKS=1');
    app(FamilyImporter::class)->import(json_decode(file_get_contents($file), true));

    expect(snapshotRows())->toEqual($before)
        ->and(Person::count())->toBe(count($real['persons']) - 1)
        ->and(Marriage::find(115)->wife_id)->toBe(29)
        ->and(Marriage::find(101)->wife_info)->toContain('بنو مخزوم')
        ->and(Person::find(238)->mother_id)->toBe(133)
        ->and(Event::query()->first()->event_date->toDateString())->toBe('2026-12-01');
});

it('writes the same format as the seed file', function () {
    $this->seed(DevFamilySeeder::class);
    $file = tempnam(sys_get_temp_dir(), 'fam').'.json';
    $this->artisan('nasab:export-json', ['path' => $file])->assertSuccessful();

    $data = json_decode(file_get_contents($file), true);
    expect($data)->toHaveKeys(['persons', 'marriages', 'events'])
        ->and($data['persons'][0])->toHaveKeys(['id', 'firstName', 'fatherId', 'motherId', 'marriageId', 'verification', 'isLocked', 'stage'])
        ->and($data['marriages'][0])->toHaveKeys(['id', 'husbandId', 'wifeId', 'wifeName', 'wifeInfo', 'originType', 'order'])
        ->and($data['persons'][2]['verification'])->toBe('oralTradition')
        ->and($data['marriages'][1]['originType'])->toBe('من خارج العائلة/القبيلة');
});

it('leaves phones and living residences out unless asked', function () {
    $this->seed(DevFamilySeeder::class);
    $file = tempnam(sys_get_temp_dir(), 'fam').'.json';
    $this->artisan('nasab:export-json', ['path' => $file])->assertSuccessful();

    $people = collect(json_decode(file_get_contents($file), true)['persons'])->keyBy('id');
    expect(file_get_contents($file))->not->toContain('0000001')
        ->and($people[6]['phone'])->toBeNull()
        ->and($people[6]['currentPlace'])->toBeNull()   // living
        ->and($people[4]['currentPlace'])->toBe('البيضاء'); // deceased keeps it
});
