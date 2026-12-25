<?php

use App\Models\Document;
use App\Models\PersonImage;
use App\Models\User;
use App\Support\Pictures;
use Database\Seeders\DevFamilySeeder;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\Storage;

/*
 * Light copies of the source pictures and documents (owner, 2026-12-25: «صور
 * المصادر بطيئة جداً في جلب وعرض الصور»): a reading copy and a thumbnail
 * beside each original, which stays as it was uploaded.
 */
beforeEach(function () {
    if (! function_exists('imagejpeg')) {
        $this->markTestSkipped('GD is needed (php -d extension=gd).');
    }
    $this->seed(DevFamilySeeder::class);
    Storage::fake('narrations');
    $this->admin = User::factory()->admin()->create();
    $this->member = User::factory()->member()->create();
});

/** A picture of [w]×[h] in blocks of colour, like a photographed page: heavy as a PNG. */
function blockPicture(int $w, int $h, string $type = 'png'): string
{
    $im = imagecreatetruecolor($w, $h);
    mt_srand(7);
    for ($y = 0; $y < $h; $y += 4) {
        for ($x = 0; $x < $w; $x += 4) {
            imagefilledrectangle($im, $x, $y, $x + 3, $y + 3, imagecolorallocate($im, mt_rand(0, 255), mt_rand(0, 255), mt_rand(0, 255)));
        }
    }
    ob_start();
    $type === 'png' ? imagepng($im) : imagejpeg($im, null, 95);

    return ob_get_clean();
}

/** A photographed page: soft shades and the grain of a camera, heavy as a PNG. */
function photoLike(int $w, int $h): string
{
    $im = imagecreatetruecolor($w, $h);
    mt_srand(7);
    for ($y = 0; $y < $h; $y++) {
        for ($x = 0; $x < $w; $x++) {
            $grain = mt_rand(-6, 6);
            imagesetpixel($im, $x, $y, (min(255, max(0, 200 + intdiv(40 * $x, $w) + $grain)) << 16)
                | (min(255, max(0, 180 + intdiv(50 * $y, $h) + $grain)) << 8)
                | min(255, max(0, 150 + $grain)));
        }
    }
    ob_start();
    imagepng($im);

    return ob_get_clean();
}

/** [jpeg] with an EXIF Orientation, as a phone writes it. */
function withOrientation(string $jpeg, int $orientation): string
{
    $tiff = "MM\x00\x2A\x00\x00\x00\x08"."\x00\x01"."\x01\x12\x00\x03\x00\x00\x00\x01".pack('n', $orientation)."\x00\x00"."\x00\x00\x00\x00";
    $app1 = "Exif\x00\x00".$tiff;

    return substr($jpeg, 0, 2)."\xFF\xE1".pack('n', strlen($app1) + 2).$app1.substr($jpeg, 2);
}

function pictureSize(string $bytes): array
{
    $i = getimagesizefromstring($bytes);

    return [$i[0], $i[1], $i['mime']];
}

function postDocument(User $u, string $name, string $bytes)
{
    return test()->actingAs($u, 'sanctum')->post('/api/v1/documents', [
        'file' => UploadedFile::fake()->createWithContent($name, $bytes),
        'title' => 'شجرة العائلة',
    ], ['Accept' => 'application/json']);
}

it('sends a lighter reading copy of the same pixels and a thumbnail, and keeps the original', function () {
    $png = photoLike(600, 800);
    $id = postDocument($this->admin, 'page.png', $png)->assertCreated()->json('id');
    $path = Document::find($id)->path;
    $disk = Storage::disk('narrations');
    expect($disk->get($path))->toBe($png);
    $disk->assertExists([Pictures::copyPath($path, 'view'), Pictures::copyPath($path, 'thumb')]);

    $view = $this->actingAs($this->member, 'sanctum')->get("/api/v1/documents/{$id}/file")->assertOk()->streamedContent();
    expect(pictureSize($view))->toBe([600, 800, 'image/jpeg'])
        ->and(strlen($view))->toBeLessThan(intdiv(strlen($png), 2));
    $thumb = $this->get("/api/v1/documents/{$id}/file?size=thumb")->assertOk()->streamedContent();
    expect(pictureSize($thumb))->toBe([300, 400, 'image/jpeg'])
        ->and(strlen($thumb))->toBeLessThan(60_000);
    expect($this->get("/api/v1/documents/{$id}/file?size=original")->assertOk()->streamedContent())->toBe($png);

    // The web: both links, kept by the browser while they last.
    $d = $this->getJson('/api/v1/documents')->json('data.0');
    foreach (['url' => [600, 800], 'thumb_url' => [300, 400]] as $link => $wh) {
        $r = $this->get($d[$link])->assertOk();
        expect($r->headers->get('Cache-Control'))->toContain('private')->toContain('max-age=3600')
            ->and(array_slice(pictureSize(file_get_contents($r->baseResponse->getFile()->getPathname())), 0, 2))->toBe($wh);
    }
});

it('cuts a large photo to 2560 on its long side and turns a phone photo upright', function () {
    $id = postDocument($this->admin, 'wide.png', blockPicture(3000, 1000))->json('id');
    $this->actingAs($this->member, 'sanctum');
    expect(pictureSize($this->get("/api/v1/documents/{$id}/file")->streamedContent()))->toBe([2560, 853, 'image/jpeg'])
        ->and(pictureSize($this->get("/api/v1/documents/{$id}/file?size=thumb")->streamedContent()))->toBe([400, 133, 'image/jpeg']);

    // Held sideways: red at the top left as stored, which is the top right as seen.
    $im = imagecreatetruecolor(300, 100);
    imagefill($im, 0, 0, imagecolorallocate($im, 255, 255, 255));
    imagefilledrectangle($im, 0, 0, 29, 29, imagecolorallocate($im, 255, 0, 0));
    ob_start();
    imagejpeg($im, null, 95);
    $photo = withOrientation(ob_get_clean(), 6);
    expect(exif_read_data('data://image/jpeg;base64,'.base64_encode($photo))['Orientation'] ?? null)->toBe(6);

    $this->actingAs($this->admin, 'sanctum')->post('/api/v1/persons/7/images', [
        'file' => UploadedFile::fake()->createWithContent('photo.jpg', $photo),
        'title' => 'صفحة',
    ], ['Accept' => 'application/json'])->assertOk();
    $image = PersonImage::query()->firstOrFail();
    foreach (['', '?size=thumb'] as $size) {
        $copy = imagecreatefromstring($this->get("/api/v1/person-images/{$image->id}/file{$size}")->assertOk()->streamedContent());
        expect([imagesx($copy), imagesy($copy)])->toBe([100, 300]);
        $red = fn (int $x, int $y) => (imagecolorat($copy, $x, $y) >> 16 & 255) > 200 && (imagecolorat($copy, $x, $y) >> 8 & 255) < 80;
        expect($red(95, 5))->toBeTrue()->and($red(5, 5))->toBeFalse();
    }
});

it('serves a file it cannot read as a picture as it is', function () {
    $id = test()->actingAs($this->admin, 'sanctum')->post('/api/v1/documents', [
        'file' => UploadedFile::fake()->create('tree.jpg', 10, 'image/jpeg'),
        'title' => 'ليست صورة',
    ], ['Accept' => 'application/json'])->assertCreated()->json('id');
    $path = Document::find($id)->path;
    $this->actingAs($this->member, 'sanctum');
    expect($this->get("/api/v1/documents/{$id}/file")->assertOk()->streamedContent())->toBe(Storage::disk('narrations')->get($path))
        ->and($this->get("/api/v1/documents/{$id}/file?size=thumb")->assertOk()->streamedContent())->toBe(Storage::disk('narrations')->get($path));
    Storage::disk('narrations')->assertMissing([Pictures::copyPath($path, 'view'), Pictures::copyPath($path, 'thumb')]);
});

it('keeps a light JPEG as it is for reading, and still makes its thumbnail', function () {
    $jpeg = blockPicture(500, 1000, 'jpeg');
    $id = postDocument($this->admin, 'page.jpg', $jpeg)->json('id');
    $this->actingAs($this->member, 'sanctum');
    $view = $this->get("/api/v1/documents/{$id}/file")->streamedContent();
    expect(strlen($view))->toBeLessThanOrEqual(strlen($jpeg))
        ->and(pictureSize($this->get("/api/v1/documents/{$id}/file?size=thumb")->streamedContent()))->toBe([200, 400, 'image/jpeg']);
});

it('makes the copies of an earlier picture when first asked, or by nasab:pictures', function () {
    $disk = Storage::disk('narrations');
    $disk->put('documents/old.png', blockPicture(600, 900));
    $disk->put('persons/7/images/old.png', blockPicture(600, 900));
    $doc = Document::query()->create(['title' => 'قديمة', 'path' => 'documents/old.png', 'created_by' => $this->admin->id]);
    PersonImage::create(['person_id' => 7, 'path' => 'persons/7/images/old.png', 'title' => 'قديمة']);

    expect(pictureSize($this->actingAs($this->member, 'sanctum')->get("/api/v1/documents/{$doc->id}/file?size=thumb")->streamedContent()))
        ->toBe([267, 400, 'image/jpeg']);
    $disk->assertExists('documents/old.png.thumb.jpg')->assertMissing('documents/old.png.view.jpg');

    $this->artisan('nasab:pictures')->expectsOutputToContain('Pictures with copies: 2; without: 0.')->assertSuccessful();
    $disk->assertExists(['documents/old.png.view.jpg', 'persons/7/images/old.png.view.jpg', 'persons/7/images/old.png.thumb.jpg']);
    $this->artisan('nasab:pictures')->assertSuccessful();
    expect(collect($disk->allFiles())->filter(fn ($f) => str_ends_with($f, '.part')))->toBeEmpty();
});

it('deletes the copies with the picture', function () {
    $id = postDocument($this->admin, 'page.png', blockPicture(100, 100))->json('id');
    $path = Document::find($id)->path;
    $this->actingAs($this->admin, 'sanctum')->post('/api/v1/persons/7/images', [
        'file' => UploadedFile::fake()->createWithContent('page.png', blockPicture(100, 100)),
        'title' => 'صفحة',
    ], ['Accept' => 'application/json'])->assertOk();
    $image = PersonImage::query()->firstOrFail();
    expect(Storage::disk('narrations')->allFiles())->toHaveCount(6);

    $this->deleteJson("/api/v1/documents/{$id}")->assertOk();
    $this->deleteJson("/api/v1/persons/7/images/{$image->id}")->assertOk();
    expect(Storage::disk('narrations')->allFiles())->toBe([]);
});

it('gives the same links for half an hour, so a browser keeps what it fetched', function () {
    postDocument($this->admin, 'page.png', blockPicture(100, 100))->assertCreated();
    $this->actingAs($this->member, 'sanctum');
    Carbon::setTestNow(Carbon::createFromTimestamp(1_800_000_060));
    $first = $this->getJson('/api/v1/documents')->json('data.0');

    Carbon::setTestNow(Carbon::createFromTimestamp(1_800_000_060 + 25 * 60));
    expect($this->getJson('/api/v1/documents')->json('data.0'))->toMatchArray(['url' => $first['url'], 'thumb_url' => $first['thumb_url']]);

    Carbon::setTestNow(Carbon::createFromTimestamp(1_800_000_060 + 40 * 60));
    expect($this->getJson('/api/v1/documents')->json('data.0.url'))->not->toBe($first['url']);
    $this->get($first['url'])->assertOk(); // still within its hour

    Carbon::setTestNow(Carbon::createFromTimestamp(1_800_000_060 + 61 * 60));
    $this->get($first['url'])->assertStatus(403);
    Carbon::setTestNow();
});
