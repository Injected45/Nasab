<?php

use App\Jobs\GenerateExport;
use App\Models\Export;
use App\Models\User;
use App\Services\GedcomExporter;
use App\Services\JsonExporter;
use App\Models\Person;
use Database\Seeders\DevFamilySeeder;
use Illuminate\Support\Facades\Queue;
use Illuminate\Support\Facades\Storage;

beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    Storage::fake('exports');
    $this->admin = User::factory()->admin()->create();
    $this->member = User::factory()->member()->create();
});

it('masks phones in JSON when not sensitive', function () {
    $out = json_decode(app(JsonExporter::class)->export(Person::all(), includeSensitive: false), true);
    expect($out['app'])->toBe('نسب برعاص')
        ->and($out['totalPersons'])->toBe(10)
        ->and(collect($out['data'])->firstWhere('id', 6)['phone'])->toBe('محجوب للخصوصية')
        ->and(collect($out['data'])->firstWhere('id', 6)['currentPlace'])->toBe('محجوب للخصوصية');
});

it('keeps phones in JSON when sensitive', function () {
    $out = json_decode(app(JsonExporter::class)->export(Person::all(), includeSensitive: true), true);
    expect(collect($out['data'])->firstWhere('id', 6)['phone'])->toBe('+218-91-0000001');
});

it('writes structurally valid GEDCOM', function () {
    $ged = app(GedcomExporter::class)->export(Person::all(), \App\Models\Marriage::all());
    $lines = explode("\n", trim($ged));
    expect($lines[0])->toBe('0 HEAD')
        ->and(end($lines))->toBe('0 TRLR')
        ->and($ged)->toContain('1 NAME سالم')
        ->and($ged)->toContain('0 @I4@ INDI')
        ->and($ged)->toContain('1 HUSB @I3@')
        ->and($ged)->toContain('1 CHIL @I4@')
        ->and($ged)->toContain('1 CHAR UTF-8')
        ->and($ged)->toContain('2 DATE 120 B.C.');
});

it('queues an export and serves it through a signed url when done', function () {
    Queue::fake();
    $id = $this->actingAs($this->member, 'sanctum')->postJson('/api/v1/exports', ['format' => 'gedcom'])
        ->assertStatus(202)->assertJsonPath('status', 'queued')->json('id');
    Queue::assertPushed(GenerateExport::class);

    (new GenerateExport($id))->handle(app(JsonExporter::class), app(GedcomExporter::class), app(\App\Services\TreeScope::class));

    $res = $this->actingAs($this->member, 'sanctum')->getJson("/api/v1/exports/{$id}")
        ->assertOk()->assertJsonPath('status', 'done');
    $this->get($res->json('download_url'))->assertOk()->assertDownload("nasab-baraas-{$id}.ged");
});

it('masks member JSON exports when hiding is on', function () {
    Queue::fake();
    $id = $this->actingAs($this->member, 'sanctum')->postJson('/api/v1/exports', ['format' => 'json'])->json('id');
    (new GenerateExport($id))->handle(app(JsonExporter::class), app(GedcomExporter::class), app(\App\Services\TreeScope::class));
    $content = Storage::disk('exports')->get(Export::find($id)->path);
    expect($content)->not->toContain('0000001');
});

it('keeps living phones out of member GEDCOM too', function () {
    Queue::fake();
    $id = $this->actingAs($this->member, 'sanctum')->postJson('/api/v1/exports', ['format' => 'gedcom'])->json('id');
    (new GenerateExport($id))->handle(app(JsonExporter::class), app(GedcomExporter::class), app(\App\Services\TreeScope::class));
    $content = Storage::disk('exports')->get(Export::find($id)->path);
    // The living person's record carries no residence; the deceased keep theirs.
    preg_match('/0 @I6@ INDI\n(.*?)\n0 @/s', $content, $living);
    preg_match('/0 @I4@ INDI\n(.*?)\n0 @/s', $content, $deceased);
    expect($content)->not->toContain('0000001')
        ->and($living[1])->not->toContain('1 RESI')
        ->and($deceased[1])->toContain('1 RESI');
});

it('hides other users exports', function () {
    Queue::fake();
    $id = $this->actingAs($this->member, 'sanctum')->postJson('/api/v1/exports', ['format' => 'json'])->json('id');
    $this->actingAs(User::factory()->member()->create(), 'sanctum')->getJson("/api/v1/exports/{$id}")->assertStatus(403);
});

it('prunes exports older than a day', function () {
    Queue::fake();
    $id = $this->actingAs($this->member, 'sanctum')->postJson('/api/v1/exports', ['format' => 'json'])->json('id');
    (new GenerateExport($id))->handle(app(JsonExporter::class), app(GedcomExporter::class), app(\App\Services\TreeScope::class));
    $path = Export::find($id)->path;
    Export::whereKey($id)->update(['created_at' => now()->subDays(2)]);

    $this->artisan('exports:prune')->assertSuccessful();
    expect(Export::find($id))->toBeNull();
    Storage::disk('exports')->assertMissing($path);
});
