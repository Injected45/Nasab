<?php

use App\Models\Person;
use App\Models\User;
use Database\Seeders\DevFamilySeeder;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;

beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    Storage::fake('narrations');
    $this->admin = User::factory()->admin()->create();
    $this->member = User::factory()->member()->create();
});

function upload(User $u, int $personId, ?UploadedFile $file = null)
{
    return test()->actingAs($u, 'sanctum')->post("/api/v1/persons/{$personId}/narration", [
        'file' => $file ?? UploadedFile::fake()->create('story.mp3', 500, 'audio/mpeg'),
        'title' => 'وصية الجد',
        'duration_sec' => 75,
    ], ['Accept' => 'application/json']);
}

it('stores a narration and exposes a signed url', function () {
    $v = $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/tree/snapshot')->json('version');

    upload($this->admin, 7)->assertOk()
        ->assertJsonPath('narration.title', 'وصية الجد')
        ->assertJsonPath('narration.duration_sec', 75)
        ->assertJsonPath('has_narration', true);

    $p = Person::find(7);
    Storage::disk('narrations')->assertExists($p->narration_path);

    $url = $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/persons/7')->json('narration.url');
    expect($url)->toContain('signature=');
    $this->get($url)->assertOk();

    $changed = collect($this->actingAs($this->admin, 'sanctum')->getJson("/api/v1/tree/changes?since={$v}")->json('persons'));
    expect($changed->firstWhere('id', 7)['has_narration'])->toBeTrue();
});

it('rejects an expired or tampered url', function () {
    upload($this->admin, 7)->assertOk();
    $url = \Illuminate\Support\Facades\URL::temporarySignedRoute('narrations.stream', now()->subMinute(), ['person' => 7]);
    $this->get($url)->assertStatus(403);
    $this->get('/api/v1/narrations/7')->assertStatus(403);
});

it('rejects files over 20 MB and non-audio', function () {
    upload($this->admin, 7, UploadedFile::fake()->create('big.mp3', 25 * 1024, 'audio/mpeg'))
        ->assertStatus(422)->assertJsonValidationErrors('file');
    upload($this->admin, 7, UploadedFile::fake()->create('x.pdf', 10, 'application/pdf'))
        ->assertStatus(422)->assertJsonValidationErrors('file');
});

it('refuses uploads from members', function () {
    upload($this->member, 9)->assertStatus(403)->assertJsonPath('message', 'رفع المرويات متاح للمشرفين والإدارة.');
});

it('deletes a narration and its file', function () {
    upload($this->admin, 7)->assertOk();
    $path = Person::find(7)->narration_path;
    $this->actingAs($this->admin, 'sanctum')->deleteJson('/api/v1/persons/7/narration')
        ->assertOk()->assertJsonPath('narration', null);
    Storage::disk('narrations')->assertMissing($path);
});
