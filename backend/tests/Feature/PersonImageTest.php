<?php

use App\Models\Person;
use App\Models\PersonImage;
use App\Models\User;
use Database\Seeders\DevFamilySeeder;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Facades\URL;

beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    Storage::fake('narrations');
    $this->admin = User::factory()->admin()->create();
    $this->member = User::factory()->member()->create();
});

function uploadImage(User $u, int $personId, ?UploadedFile $file = null, string $title = 'مجلة صفحة ١٢')
{
    return test()->actingAs($u, 'sanctum')->post("/api/v1/persons/{$personId}/images", [
        'file' => $file ?? UploadedFile::fake()->create('page.jpg', 800, 'image/jpeg'),
        'title' => $title,
    ], ['Accept' => 'application/json']);
}

it('keeps several source pictures, each behind a signed url', function () {
    $v = $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/tree/snapshot')->json('version');
    $version = Person::find(7)->version;

    uploadImage($this->admin, 7)->assertOk()->assertJsonPath('images.0.title', 'مجلة صفحة ١٢');
    uploadImage($this->admin, 7, title: 'كتاب')->assertOk()->assertJsonCount(2, 'images');

    expect(Person::find(7)->version)->toBe($version + 2);
    $images = PersonImage::query()->orderBy('id')->get();
    Storage::disk('narrations')->assertExists($images[0]->path);
    Storage::disk('narrations')->assertExists($images[1]->path);

    $url = $this->actingAs($this->member, 'sanctum')->getJson('/api/v1/persons/7')->json('images.0.url');
    expect($url)->toContain('signature=');
    $this->get($url)->assertOk();

    $changed = collect($this->actingAs($this->admin, 'sanctum')->getJson("/api/v1/tree/changes?since={$v}")->json('persons'));
    expect($changed->firstWhere('id', 7))->not->toBeNull()->not->toHaveKey('images');
    $this->assertDatabaseHas('audit_logs', ['action' => 'image.uploaded']);
});

it('rejects an unsigned or expired url', function () {
    uploadImage($this->admin, 7)->assertOk();
    $id = PersonImage::query()->value('id');
    $this->get("/api/v1/person-images/{$id}")->assertStatus(403);
    $this->get(URL::temporarySignedRoute('person-images.stream', now()->subMinute(), ['image' => $id]))->assertStatus(403);
});

it('accepts only pictures up to 15 MB, with a title', function () {
    uploadImage($this->admin, 7, UploadedFile::fake()->create('x.pdf', 10, 'application/pdf'))
        ->assertStatus(422)->assertJsonValidationErrors('file');
    uploadImage($this->admin, 7, UploadedFile::fake()->create('x.svg', 10, 'image/svg+xml'))
        ->assertStatus(422)->assertJsonValidationErrors('file');
    uploadImage($this->admin, 7, UploadedFile::fake()->create('big.jpg', 16 * 1024, 'image/jpeg'))
        ->assertStatus(422)->assertJsonValidationErrors('file');
    uploadImage($this->admin, 7, title: '')->assertStatus(422)->assertJsonValidationErrors('title');
    expect(PersonImage::query()->count())->toBe(0);
});

it('stops at twenty pictures and keeps no file for the refused one', function () {
    foreach (range(1, 20) as $n) {
        PersonImage::create(['person_id' => 7, 'path' => "persons/7/images/{$n}.jpg", 'title' => "{$n}"]);
    }
    uploadImage($this->admin, 7)->assertStatus(422)->assertJsonValidationErrors('file');
    expect(Storage::disk('narrations')->allFiles())->toBe([]);
});

it('refuses uploads and deletes from members', function () {
    uploadImage($this->member, 9)->assertStatus(403)->assertJsonPath('message', 'رفع صور المصادر متاح للمشرفين والإدارة.');
    uploadImage($this->admin, 9)->assertOk();
    $id = PersonImage::query()->value('id');
    $this->actingAs($this->member, 'sanctum')->deleteJson("/api/v1/persons/9/images/{$id}")->assertStatus(403);
    expect(PersonImage::query()->count())->toBe(1);
});

it('deletes a picture and its file, only through its own person', function () {
    uploadImage($this->admin, 7)->assertOk();
    $image = PersonImage::query()->firstOrFail();
    $this->actingAs($this->admin, 'sanctum')->deleteJson("/api/v1/persons/9/images/{$image->id}")->assertStatus(404);
    $this->actingAs($this->admin, 'sanctum')->deleteJson("/api/v1/persons/7/images/{$image->id}")
        ->assertOk()->assertJsonCount(0, 'images');
    Storage::disk('narrations')->assertMissing($image->path);
    $this->assertDatabaseHas('audit_logs', ['action' => 'image.deleted']);
});

it('moves the pictures to the kept record on a merge', function () {
    uploadImage($this->admin, 9)->assertOk();
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons/9/merge', ['target_id' => 7])->assertOk();
    expect(PersonImage::query()->value('person_id'))->toBe(7);
});
