<?php

use App\Models\ChatMessage;
use App\Models\User;
use App\Support\Pictures;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

/*
 * Pictures in المحادثات (owner, 2026-12-25: «امكانية لاظافة ورفع صور
 * وارسالها في المحادثات»): sent like a recording, read only by those who read
 * the room, served as light copies, gone with the message.
 */
beforeEach(function () {
    if (! function_exists('imagejpeg')) {
        $this->markTestSkipped('GD is needed (php -d extension=gd).');
    }
    Storage::fake('narrations');
    $this->admin = User::factory()->admin()->create(['name' => 'مدير النظام']);
    $this->ali = User::factory()->member()->create(['name' => 'علي']);
    $this->omar = User::factory()->member()->create(['name' => 'عمر']);
    $this->zaid = User::factory()->member()->create(['name' => 'زيد']);
    $this->send = fn (User $u, array $data, array $headers = []) => $this->actingAs($u, 'sanctum')
        ->post('/api/v1/chat/messages', $data, ['Accept' => 'application/json', ...$headers]);
});

/** A photo of [w]×[h]; [orientation] as a phone writes it in the EXIF. */
function chatPhoto(int $w, int $h, int $orientation = 1, string $type = 'jpeg'): UploadedFile
{
    $im = imagecreatetruecolor($w, $h);
    mt_srand(3);
    for ($y = 0; $y < $h; $y += 8) {
        for ($x = 0; $x < $w; $x += 8) {
            imagefilledrectangle($im, $x, $y, $x + 7, $y + 7, imagecolorallocate($im, mt_rand(0, 255), mt_rand(0, 255), mt_rand(0, 255)));
        }
    }
    ob_start();
    $type === 'png' ? imagepng($im) : imagejpeg($im, null, 95);
    $bytes = ob_get_clean();
    if ($orientation !== 1) {
        $app1 = "Exif\x00\x00MM\x00\x2A\x00\x00\x00\x08\x00\x01\x01\x12\x00\x03\x00\x00\x00\x01".pack('n', $orientation)."\x00\x00\x00\x00\x00\x00";
        $bytes = substr($bytes, 0, 2)."\xFF\xE1".pack('n', strlen($app1) + 2).$app1.substr($bytes, 2);
    }

    return UploadedFile::fake()->createWithContent($type === 'png' ? 'photo.png' : 'photo.jpg', $bytes);
}

it('sends a picture with or without words, to those who read the room only, as light copies', function () {
    $sent = ($this->send)($this->ali, ['room' => 'direct', 'with' => $this->omar->id, 'body' => 'صورة الشجرة', 'image' => chatPhoto(1200, 900)])
        ->assertCreated()
        ->assertJsonPath('data.has_image', true)
        ->assertJsonPath('data.image_w', 1200)
        ->assertJsonPath('data.image_h', 900)
        ->assertJsonPath('data.body', 'صورة الشجرة')
        ->assertJsonPath('data.has_voice', false)
        ->json('data');
    $path = ChatMessage::query()->find($sent['id'])->image_path;
    expect($path)->toStartWith("chat/{$this->ali->id}/")->toEndWith('.jpg');
    Storage::disk('narrations')->assertExists([$path, Pictures::copyPath($path, 'view'), Pictures::copyPath($path, 'thumb')]);

    // The app keeps it: the thumbnail for the bubble, the reading copy to open.
    $this->actingAs($this->omar, 'sanctum');
    $thumb = $this->get("/api/v1/chat/messages/{$sent['id']}/image?size=thumb")->assertOk()->streamedContent();
    expect(array_slice(getimagesizefromstring($thumb), 0, 2))->toBe([400, 300]);
    $view = $this->get("/api/v1/chat/messages/{$sent['id']}/image")->assertOk();
    expect($view->headers->get('X-Content-Type-Options'))->toBe('nosniff')
        ->and(array_slice(getimagesizefromstring($view->streamedContent()), 0, 2))->toBe([1200, 900]);

    // The web reads it by its links, kept by the browser while they last.
    $row = $this->getJson("/api/v1/chat/messages?room=direct&with={$this->ali->id}")->json('data.0');
    expect($row['image_url'])->toContain('signature=')->and($row['image_thumb_url'])->toContain('size=thumb');
    expect($this->get($row['image_thumb_url'])->assertOk()->headers->get('Cache-Control'))->toContain('private');
    $this->get(Str::before($row['image_url'], '?'))->assertForbidden();

    // Nobody else: not a third subscriber, not the administration.
    $this->actingAs($this->zaid, 'sanctum')->get("/api/v1/chat/messages/{$sent['id']}/image")->assertNotFound();
    $this->actingAs($this->admin, 'sanctum')->get("/api/v1/chat/messages/{$sent['id']}/image")->assertNotFound();

    // A picture alone, in المجلس; the lists say a picture came last.
    ($this->send)($this->omar, ['room' => 'board', 'image' => chatPhoto(300, 200, type: 'png')])->assertCreated()->assertJsonPath('data.body', '');
    $this->actingAs($this->admin, 'sanctum')->getJson('/api/v1/chat/board')->assertJsonPath('data.0.last_image', true);
    $this->actingAs($this->ali, 'sanctum')->getJson('/api/v1/chat/direct')->assertJsonPath('data.0.last_image', true);
});

it('gives the size of a phone photo as it is seen', function () {
    ($this->send)($this->ali, ['room' => 'hall', 'image' => chatPhoto(300, 100, orientation: 6)])
        ->assertCreated()->assertJsonPath('data.image_w', 100)->assertJsonPath('data.image_h', 300);
});

it('takes a phone photo by what it is, whatever its file is called', function () {
    // A real upload (a fake one reports the kind of its name): the kind is read from the bytes.
    $real = function (string $name, UploadedFile $photo): UploadedFile {
        $path = tempnam(sys_get_temp_dir(), 'chat');
        file_put_contents($path, $photo->getContent());

        return new UploadedFile($path, $name, null, null, true);
    };
    $id = ($this->send)($this->ali, ['room' => 'hall', 'image' => $real('IMG_0001.JPG', chatPhoto(120, 80))])
        ->assertCreated()->assertJsonPath('data.image_w', 120)->json('data.id');
    expect(ChatMessage::query()->find($id)->image_path)->toEndWith('.jpg');

    $id = ($this->send)($this->ali, ['room' => 'hall', 'image' => $real('screenshot.jpg', chatPhoto(120, 80, type: 'png'))])
        ->assertCreated()->json('data.id');
    expect(ChatMessage::query()->find($id)->image_path)->toEndWith('.png');
});

it('refuses what is no picture, a picture over 15 MB, and a picture with a recording', function () {
    ($this->send)($this->ali, ['room' => 'hall', 'image' => UploadedFile::fake()->create('a.pdf', 10, 'application/pdf')])
        ->assertStatus(422)->assertJsonPath('errors.image.0', 'الصورة: JPG أو PNG أو WEBP.');
    ($this->send)($this->ali, ['room' => 'hall', 'image' => UploadedFile::fake()->create('big.jpg', 15361, 'image/jpeg')])
        ->assertStatus(422)->assertJsonPath('errors.image.0', 'الصورة أكبر من 15 ميغابايت. اختر صورة أصغر.');
    ($this->send)($this->ali, ['room' => 'hall', 'image' => UploadedFile::fake()->create('zero.jpg', 4, 'image/jpeg')])
        ->assertStatus(422)->assertJsonPath('errors.image.0', 'تعذرت قراءة الصورة.');
    ($this->send)($this->ali, [
        'room' => 'hall',
        'image' => chatPhoto(40, 40),
        'voice' => UploadedFile::fake()->create('c.m4a', 4, 'audio/mp4'),
        'voice_ms' => 2000,
    ])->assertStatus(422)->assertJsonPath('errors.image.0', 'أرسل الصورة وحدها أو المقطع وحده.');
    expect(Storage::disk('narrations')->allFiles())->toBe([])->and(ChatMessage::count())->toBe(0);
});

it('removes the picture and its copies with the message, deleted or cleared, and from the saved answer', function () {
    $one = ($this->send)($this->ali, ['room' => 'hall', 'image' => chatPhoto(500, 500)], ['Idempotency-Key' => (string) Str::uuid()])->json('data.id');
    ($this->send)($this->ali, ['room' => 'board', 'image' => chatPhoto(500, 500)])->assertCreated();
    expect(Storage::disk('narrations')->allFiles())->toHaveCount(6);

    $this->actingAs($this->ali, 'sanctum')->deleteJson("/api/v1/chat/messages/{$one}")->assertOk()
        ->assertJsonPath('data.has_image', false)->assertJsonPath('data.image_url', null);
    expect(Storage::disk('narrations')->allFiles())->toHaveCount(3);
    $saved = json_decode((string) DB::table('idempotency_keys')->value('body'), true);
    expect($saved['data']['has_image'])->toBeFalse()->and($saved['data']['image_url'])->toBeNull();
    $this->actingAs($this->ali, 'sanctum')->get("/api/v1/chat/messages/{$one}/image")->assertNotFound();

    $this->actingAs($this->admin, 'sanctum')->deleteJson("/api/v1/chat/board/{$this->ali->id}")->assertOk();
    expect(Storage::disk('narrations')->allFiles())->toBe([]);
});
