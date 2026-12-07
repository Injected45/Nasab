<?php

use App\Models\AuditLog;
use App\Models\Marriage;
use App\Models\Person;
use App\Services\LineageService;
use App\Services\TreeVersion;
use Database\Seeders\DevFamilySeeder;

$mini = __DIR__.'/../Fixtures/mini_family.json';
$real = __DIR__.'/../../database/data/prophet_family.json';

it('imports an app export into an empty database keeping ids', function () use ($mini) {
    $this->artisan('nasab:import-json', ['path' => $mini])->assertSuccessful();

    $f = Person::find(5);
    expect(Person::count())->toBe(3)
        ->and($f->first_name)->toBe('فاطمة')
        ->and($f->gender->value)->toBe('female')
        ->and($f->father_id)->toBe(2)
        ->and($f->marriage_id)->toBe(101)
        ->and($f->verification->value)->toBe('documented')
        ->and($f->stage)->toBe(2)
        ->and($f->burial_place)->toBe('البقيع')
        ->and(Person::find(1)->verification->value)->toBe('historical_source')
        ->and(Person::find(1)->is_locked)->toBeTrue()
        ->and(Marriage::find(101)->origin_type->value)->toBe('outside')
        ->and(Person::find(5)->first_name_normalized)->toBe('فاطمه')
        ->and(app(TreeVersion::class)->current())->toBeGreaterThan(0)
        ->and(AuditLog::where('action', 'tree.imported')->count())->toBe(1);
});

it('remaps ids when the database already has people', function () use ($mini) {
    $this->seed(DevFamilySeeder::class);
    $this->artisan('nasab:import-json', ['path' => $mini])->assertSuccessful();

    $fatima = Person::where('first_name', 'فاطمة')->first();
    $abd = Person::find($fatima->father_id);
    expect(Person::count())->toBe(13)
        ->and($abd->first_name)->toBe('عبدالمطلب')
        ->and(Person::find($abd->father_id)->first_name)->toBe('هاشم')
        ->and(Marriage::find($fatima->marriage_id)->husband_id)->toBe($abd->id)
        // The demo family is untouched.
        ->and(Person::find(7)->first_name)->toBe('المهدي');
});

it('refuses files with broken links and writes nothing', function () {
    $bad = tempnam(sys_get_temp_dir(), 'fam');
    file_put_contents($bad, json_encode(['persons' => [
        ['id' => 1, 'firstName' => 'أ', 'fatherId' => 99, 'gender' => 'male', 'isAlive' => false, 'verification' => 'documented', 'isLocked' => false],
    ], 'marriages' => []]));

    $this->artisan('nasab:import-json', ['path' => $bad])->assertFailed();
    expect(Person::count())->toBe(0);
});

it('refuses cycles', function () {
    $bad = tempnam(sys_get_temp_dir(), 'fam');
    file_put_contents($bad, json_encode(['persons' => [
        ['id' => 1, 'firstName' => 'أ', 'fatherId' => 2, 'gender' => 'male', 'isAlive' => false, 'verification' => 'documented', 'isLocked' => false],
        ['id' => 2, 'firstName' => 'ب', 'fatherId' => 1, 'gender' => 'male', 'isAlive' => false, 'verification' => 'documented', 'isLocked' => false],
    ], 'marriages' => []]));

    $this->artisan('nasab:import-json', ['path' => $bad])->assertFailed();
    expect(Person::count())->toBe(0);
});

it('imports the real Baraasa family file intact', function () use ($real) {
    $this->artisan('nasab:import-json', ['path' => $real])->assertSuccessful();

    $source = json_decode(file_get_contents($real), true);
    expect(Person::count())->toBe(count($source['persons']))
        ->and(Marriage::count())->toBe(count($source['marriages']));

    // «برعاص» (66) → … → الحسن (34) → علي (33) → أبو طالب (8) → … → آدم (118):
    // the database chain must equal the chain traced in the source file.
    $fathers = array_column($source['persons'], 'fatherId', 'id');
    $expected = [];
    for ($id = 66; $id !== null; $id = $fathers[$id]) {
        $expected[] = $id;
    }
    $chain = app(LineageService::class)->ancestorIds(66);
    expect(Person::find(66)->nickname)->toBe('برعاص')
        ->and($chain)->toBe($expected)
        ->and($chain)->toContain(34, 33, 8)
        ->and(end($chain))->toBe(118);

    foreach ($source['persons'] as $p) {
        expect(Person::find($p['id'])->father_id)->toBe($p['fatherId']);
    }
});

// The source file links wives (marriages.wifeId) and mothers (persons.motherId)
// to person records; both must survive import, remapping and export.
it('keeps wife and mother links from the family file', function () use ($real) {
    $this->artisan('nasab:import-json', ['path' => $real])->assertSuccessful();

    expect(Marriage::find(115)->wife_id)->toBe(29)       // فاطمة الزهراء, wife of علي
        ->and(Marriage::find(120)->wife_id)->toBeNull()
        ->and(Person::find(238)->mother_id)->toBe(133)
        ->and(Person::whereNotNull('mother_id')->count())->toBe(4)
        ->and(Marriage::find(132)->wife_id)->toBe(294)   // مرزوقة, wife of صالح بن أدم, linked to her own record
        ->and(Marriage::find(136)->wife_id)->toBe(174)   // كاملة يونس فضيل محمود الشوبكي, second wife of عبدالله (205)
        ->and(Marriage::find(135)->wife_id)->toBe(307)   // رابحة عيسى معيوف, first wife of عبدالله (205): her own record, outside every line
        ->and(Marriage::whereNotNull('wife_id')->count())->toBe(10);
});

it('remaps wife and mother links when ids are remapped', function () use ($real) {
    $this->seed(DevFamilySeeder::class);
    $this->artisan('nasab:import-json', ['path' => $real])->assertSuccessful();

    $hareebiya = Person::where('first_name', 'الحريبية')->first();
    $source = collect(json_decode(file_get_contents($real), true)['persons'])->keyBy('id');
    expect(Person::find($hareebiya->mother_id)->first_name)->toBe($source[133]['firstName']);
});

it('refuses a mother or wife missing from the file', function () {
    $bad = tempnam(sys_get_temp_dir(), 'fam');
    file_put_contents($bad, json_encode(['persons' => [
        ['id' => 1, 'firstName' => 'أ', 'gender' => 'male', 'isAlive' => false, 'verification' => 'documented', 'isLocked' => false, 'motherId' => 99],
    ], 'marriages' => []]));
    $this->artisan('nasab:import-json', ['path' => $bad])->assertFailed();
    expect(Person::count())->toBe(0);
});

