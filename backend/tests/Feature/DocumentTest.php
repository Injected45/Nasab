<?php

use App\Models\Document;
use App\Models\Person;
use App\Models\User;
use Database\Seeders\DevFamilySeeder;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Facades\URL;

/*
 * «الوثائق والمصادر» (owner, 2026-12-24): pictures of the family's documents
 * that every member reads. Only the super admin adds, edits and deletes them.
 */
beforeEach(function () {
    $this->seed(DevFamilySeeder::class);
    Storage::fake('narrations');
    $this->admin = User::factory()->admin()->create();
    $this->member = User::factory()->member()->create();
});

function uploadDocument(User $u, array $fields = [], ?UploadedFile $file = null)
{
    return test()->actingAs($u, 'sanctum')->post('/api/v1/documents', [
        'file' => $file ?? UploadedFile::fake()->create('tree.jpg', 900, 'image/jpeg'),
        'title' => 'شجرة العائلة بخط اليد',
        ...$fields,
    ], ['Accept' => 'application/json']);
}

it('keeps a document with the persons it names, for every member to read', function () {
    $tree = Person::find(7)->version;
    $v = $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/tree/snapshot')->json('version');

    $id = uploadDocument($this->admin, ['note' => 'كتبها الجد سنة 1950', 'person_ids' => [7, 3]])
        ->assertCreated()
        ->assertJsonPath('title', 'شجرة العائلة بخط اليد')
        ->assertJsonPath('note', 'كتبها الجد سنة 1950')
        ->assertJsonPath('person_ids', [3, 7])
        ->assertJsonPath('ext', 'jpg')
        ->json('id');
    Storage::disk('narrations')->assertExists(Document::find($id)->path);
    expect(Document::find($id)->path)->toStartWith('documents/');
    $this->assertDatabaseHas('audit_logs', ['action' => 'document.created', 'subject_type' => 'document', 'subject_id' => $id]);

    // No tree row changes: a document is not a person's field.
    expect(Person::find(7)->version)->toBe($tree);
    $this->actingAs($this->admin, 'sanctum')->getJson("/api/v1/tree/changes?since={$v}")->assertJsonPath('persons', []);

    $list = $this->actingAs($this->member, 'sanctum')->getJson('/api/v1/documents')->assertOk();
    expect($list->json('data'))->toHaveCount(1)
        ->and($list->json('data.0.person_ids'))->toBe([3, 7])
        ->and($list->json('data.0.url'))->toContain('signature=');
    $this->get($list->json('data.0.url'))->assertOk();
    $this->actingAs($this->member, 'sanctum')->get("/api/v1/documents/{$id}/file")->assertOk();
});

it('lists the newest first', function () {
    uploadDocument($this->admin, ['title' => 'الأولى'])->assertCreated();
    uploadDocument($this->admin, ['title' => 'الثانية'])->assertCreated();
    $titles = collect($this->actingAs($this->member, 'sanctum')->getJson('/api/v1/documents')->json('data'))->pluck('title')->all();
    expect($titles)->toBe(['الثانية', 'الأولى']);
});

it('lets only the super admin add, edit or delete one', function () {
    uploadDocument($this->member)->assertStatus(403)->assertJsonPath('message', 'إضافة الوثائق وتعديلها للإدارة العليا فقط.');
    $supervisor = User::factory()->supervisor(3)->create();
    uploadDocument($supervisor)->assertStatus(403);
    expect(Storage::disk('narrations')->allFiles())->toBe([]);

    $id = uploadDocument($this->admin)->json('id');
    $this->actingAs($this->member, 'sanctum')->putJson("/api/v1/documents/{$id}", ['title' => 'x'])->assertStatus(403);
    $this->actingAs($this->member, 'sanctum')->deleteJson("/api/v1/documents/{$id}")->assertStatus(403);
    expect(Document::find($id)->title)->toBe('شجرة العائلة بخط اليد');
});

it('edits the title, the note and the names it links to', function () {
    $id = uploadDocument($this->admin, ['person_ids' => [7]])->json('id');

    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/documents/{$id}", ['person_ids' => [4, 6]])
        ->assertOk()->assertJsonPath('person_ids', [4, 6])->assertJsonPath('title', 'شجرة العائلة بخط اليد');
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/documents/{$id}", ['title' => 'مشجرة قديمة', 'note' => null])
        ->assertOk()->assertJsonPath('title', 'مشجرة قديمة')->assertJsonPath('note', null)->assertJsonPath('person_ids', [4, 6]);
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/documents/{$id}", ['person_ids' => []])
        ->assertOk()->assertJsonPath('person_ids', []);
    $this->actingAs($this->admin, 'sanctum')->putJson("/api/v1/documents/{$id}", ['title' => ''])
        ->assertStatus(422)->assertJsonPath('errors.title.0', 'اكتب عنوان الوثيقة.');
    $this->assertDatabaseHas('audit_logs', ['action' => 'document.updated', 'subject_id' => $id]);
});

it('deletes one with its file', function () {
    $id = uploadDocument($this->admin, ['person_ids' => [7]])->json('id');
    $path = Document::find($id)->path;

    $this->actingAs($this->admin, 'sanctum')->deleteJson("/api/v1/documents/{$id}")->assertOk();
    expect(Document::find($id))->toBeNull();
    $this->assertDatabaseMissing('document_person', ['document_id' => $id]);
    Storage::disk('narrations')->assertMissing($path);
    $this->assertDatabaseHas('audit_logs', ['action' => 'document.deleted', 'subject_id' => $id]);
    $this->actingAs($this->admin, 'sanctum')->deleteJson("/api/v1/documents/{$id}")->assertNotFound();
});

it('accepts only a picture up to 20 MB, with a title and names in the tree', function () {
    uploadDocument($this->admin, file: UploadedFile::fake()->create('x.pdf', 10, 'application/pdf'))
        ->assertStatus(422)->assertJsonValidationErrors('file');
    uploadDocument($this->admin, file: UploadedFile::fake()->create('big.jpg', 21 * 1024, 'image/jpeg'))
        ->assertStatus(422)->assertJsonPath('errors.file.0', 'الصورة أكبر من 20 ميغابايت. اختر صورة أصغر.');
    uploadDocument($this->admin, ['title' => ''])->assertStatus(422)->assertJsonValidationErrors('title');
    uploadDocument($this->admin, ['title' => str_repeat('ا', 151)])->assertStatus(422)->assertJsonValidationErrors('title');
    uploadDocument($this->admin, ['person_ids' => [999]])->assertStatus(422)
        ->assertJsonPath('errors', ['person_ids.0' => ['أحد الأسماء المختارة لم يعد في الشجرة.']]);
    expect(Storage::disk('narrations')->allFiles())->toBe([])->and(Document::count())->toBe(0);
});

it('rejects an unsigned or expired link', function () {
    $id = uploadDocument($this->admin)->json('id');
    $this->get("/api/v1/document-files/{$id}")->assertStatus(403);
    $this->get(URL::temporarySignedRoute('documents.stream', now()->subMinute(), ['document' => $id]))->assertStatus(403);
    app('auth')->forgetGuards();
    $this->get("/api/v1/documents/{$id}/file", ['Accept' => 'application/json'])->assertStatus(401);
});

it('drops a name deleted from the tree, and follows a merge', function () {
    $id = uploadDocument($this->admin, ['person_ids' => [7, 9, 10]])->json('id');
    Person::find(9)->delete();
    // 10 is the duplicate of 4 in the demo family.
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons/10/merge', ['target_id' => 4])->assertOk();

    $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/documents')->assertJsonPath('data.0.person_ids', [4, 7]);
});

it('merges a person named twice in one document into one link', function () {
    uploadDocument($this->admin, ['person_ids' => [4, 10]])->assertCreated();
    $this->actingAs($this->admin, 'sanctum')->postJson('/api/v1/persons/10/merge', ['target_id' => 4])->assertOk();
    expect(\DB::table('document_person')->pluck('person_id')->all())->toBe([4]);
});

it('keeps the documents for a device without internet, without links', function () {
    uploadDocument($this->admin, ['note' => 'نبذة', 'person_ids' => [7]])->assertCreated();

    $pack = $this->actingAs($this->member, 'sanctum')->getJson('/api/v1/offline')->assertOk();
    $doc = $pack->json('sections.documents.data.0');
    expect($doc)->toMatchArray(['title' => 'شجرة العائلة بخط اليد', 'note' => 'نبذة', 'ext' => 'jpg', 'person_ids' => [7]])
        ->and($doc)->not->toHaveKey('url');

    // Unchanged, it travels as its hash alone.
    $hash = $pack->json('sections.documents.hash');
    $again = $this->actingAs($this->member, 'sanctum')->getJson('/api/v1/offline?known[documents]='.$hash)->json('sections.documents');
    expect($again)->toBe(['hash' => $hash]);
});
