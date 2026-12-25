<?php

namespace App\Support;

use App\Http\Controllers\Api\V1\NarrationController;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Facades\URL;
use Illuminate\Support\Str;
use Symfony\Component\HttpFoundation\Response;

/**
 * Light copies of the pictures of «صور المصادر» and «الوثائق والمصادر»
 * (owner, 2026-12-25: «صور المصادر بطيئة جداً في جلب وعرض الصور»). A page kept
 * as a screenshot was a PNG of 3.5 MB, downloaded whole even for a thumbnail.
 *
 * Beside each picture lie:
 * - a reading copy (`<path>.view.jpg`): the same pixels up to VIEW_SIDE, JPEG
 *   q90, because a page is read at 8× zoom (a measured PNG page: 3.6 MB → 0.65 MB);
 * - a thumbnail (`<path>.thumb.jpg`, THUMB_SIDE on its long side) for the lists.
 *
 * The original is never changed: it stays the source, and `?size=original`
 * serves it. A copy that cannot be made (no GD, a file that is no picture, too
 * many pixels for the memory of a request) is never an error: the original is
 * served in its place. The copies are made after an upload, by `nasab:pictures`
 * for the earlier ones, and otherwise the first time they are asked for.
 */
final class Pictures
{
    /** The disk of the narrations, the source pictures and the documents. */
    public const DISK = NarrationController::DISK;

    public const VIEW = 'view';

    public const THUMB = 'thumb';

    public const ORIGINAL = 'original';

    public const VIEW_SIDE = 2560;

    public const VIEW_QUALITY = 90;

    public const THUMB_SIDE = 400;

    public const THUMB_QUALITY = 75;

    /** Beyond this, decoding would need more memory than a request may take. */
    public const MAX_PIXELS = 40_000_000;

    /** The size a request asks for (`?size=`): the reading copy unless it says otherwise. */
    public static function size(?string $asked): string
    {
        return in_array($asked, [self::THUMB, self::ORIGINAL], true) ? $asked : self::VIEW;
    }

    public static function copyPath(string $path, string $size): string
    {
        return $size === self::ORIGINAL ? $path : "{$path}.{$size}.jpg";
    }

    /** The file to send for [size]: its copy, made now when it is not there yet. */
    public static function pathFor(string $path, string $size): string
    {
        if ($size === self::ORIGINAL) {
            return $path;
        }
        $copy = self::copyPath($path, $size);

        return Storage::disk(self::DISK)->exists($copy) || self::make($path, $size) ? $copy : $path;
    }

    /** Makes both copies. Never fails the write it follows. */
    public static function prepare(string $path): void
    {
        try {
            self::pathFor($path, self::THUMB);
            self::pathFor($path, self::VIEW);
        } catch (\Throwable) {
            // Made when first asked for.
        }
    }

    /** The picture and its copies. */
    public static function delete(string $path): void
    {
        Storage::disk(self::DISK)->delete([$path, self::copyPath($path, self::VIEW), self::copyPath($path, self::THUMB)]);
    }

    /**
     * A signed link that stays the same for half an hour (it expires 30 to 60
     * minutes after it is given): the browser keeps a picture it has fetched,
     * and a screen that asks for the links again does not start it over.
     */
    public static function link(string $route, array $parameters, string $size = self::VIEW): string
    {
        $window = 1800;
        $expires = now()->setTimestamp((intdiv(now()->getTimestamp(), $window) + 2) * $window);

        return URL::temporarySignedRoute($route, $expires, $size === self::VIEW ? $parameters : [...$parameters, 'size' => $size]);
    }

    /** What the web's signed links answer: the file, kept by the browser while its link lasts. */
    public static function stream(string $path, string $size): Response
    {
        $disk = Storage::disk(self::DISK);
        abort_unless($disk->exists($path), 404);
        $file = self::pathFor($path, $size);

        if (config('filesystems.disks.'.self::DISK.'.driver') === 'local') {
            return response()->file($disk->path($file))->setPrivate()->setMaxAge(3600);
        }

        return redirect()->away($disk->temporaryUrl($file, now()->addMinutes(30)));
    }

    private static function make(string $path, string $size): bool
    {
        if (! function_exists('imagecreatefromstring')) {
            return false;
        }
        $disk = Storage::disk(self::DISK);
        $part = null;
        try {
            $bytes = $disk->get($path);
            $info = $bytes ? @getimagesizefromstring($bytes) : false;
            if ($info === false || $info[0] < 1 || $info[1] < 1 || $info[0] * $info[1] > self::MAX_PIXELS) {
                return false;
            }
            $jpeg = self::encode($bytes, $info[2], $size);
            if ($jpeg === null) {
                return false;
            }
            // Written whole, then put in place: a reader never gets half of it.
            $part = self::copyPath($path, $size).'.'.Str::random(8).'.part';
            if (! $disk->put($part, $jpeg) || ! $disk->move($part, self::copyPath($path, $size))) {
                return false;
            }
            $part = null;

            return true;
        } catch (\Throwable) {
            return false;
        } finally {
            if ($part !== null) {
                try {
                    $disk->delete($part);
                } catch (\Throwable) {
                }
            }
        }
    }

    /**
     * The copy of [bytes] for [size], or null when GD cannot read them. A
     * function of its own: its pictures are freed when it returns, before the
     * memory limit is put back (PHP refuses one below what is in use).
     */
    private static function encode(string $bytes, int $type, string $size): ?string
    {
        $memory = ini_get('memory_limit');
        if ($memory !== '-1') {
            // A 40 MP photo takes about 400 MB while it is turned and scaled.
            ini_set('memory_limit', '640M');
        }
        try {
            $jpeg = self::draw($bytes, $type, $size);
        } finally {
            gc_collect_cycles();
            @ini_set('memory_limit', $memory);
        }

        return $jpeg;
    }

    private static function draw(string $bytes, int $type, string $size): ?string
    {
        $image = @imagecreatefromstring($bytes);
        if ($image === false) {
            return null;
        }
        [$image, $turned] = self::upright($image, $bytes, $type);

        $w = imagesx($image);
        $h = imagesy($image);
        $scale = min(1, ($size === self::THUMB ? self::THUMB_SIDE : self::VIEW_SIDE) / max($w, $h));
        $tw = max(1, (int) round($w * $scale));
        $th = max(1, (int) round($h * $scale));
        // On white: a PNG's clear parts would be black in a JPEG.
        $out = imagecreatetruecolor($tw, $th);
        imagefill($out, 0, 0, imagecolorallocate($out, 255, 255, 255));
        imagecopyresampled($out, $image, 0, 0, 0, 0, $tw, $th, $w, $h);
        unset($image);
        imageinterlace($out, true);
        ob_start();
        imagejpeg($out, null, $size === self::THUMB ? self::THUMB_QUALITY : self::VIEW_QUALITY);
        $jpeg = ob_get_clean();

        // A light JPEG already: its own bytes are lighter than a copy of them.
        return $size === self::VIEW && $scale >= 1 && ! $turned && $type === IMAGETYPE_JPEG && strlen($jpeg) >= strlen($bytes)
            ? $bytes
            : $jpeg;
    }

    /**
     * A phone's photo is stored as the camera held it, with the way to turn
     * it in its EXIF; GD reads the pixels only. The copy is turned upright,
     * because a JPEG made by GD keeps no EXIF.
     *
     * @return array{0: \GdImage, 1: bool} the picture and whether it was turned
     */
    private static function upright(\GdImage $image, string $bytes, int $type): array
    {
        $orientation = $type === IMAGETYPE_JPEG ? self::orientation($bytes) : 1;
        $flip = fn (int $mode) => imageflip($image, $mode);
        switch ($orientation) {
            case 2:
                $flip(IMG_FLIP_HORIZONTAL);
                break;
            case 3:
                $image = imagerotate($image, 180, 0);
                break;
            case 4:
                $flip(IMG_FLIP_VERTICAL);
                break;
            case 5:
                $flip(IMG_FLIP_VERTICAL);
                $image = imagerotate($image, -90, 0);
                break;
            case 6:
                $image = imagerotate($image, -90, 0);
                break;
            case 7:
                $flip(IMG_FLIP_VERTICAL);
                $image = imagerotate($image, 90, 0);
                break;
            case 8:
                $image = imagerotate($image, 90, 0);
                break;
            default:
                return [$image, false];
        }

        return [$image, true];
    }

    /** A JPEG's EXIF Orientation (1 to 8): 1 when it has none. */
    private static function orientation(string $bytes): int
    {
        if (! function_exists('exif_read_data')) {
            return 1;
        }
        $stream = fopen('php://memory', 'r+b');
        fwrite($stream, $bytes);
        rewind($stream);
        $exif = @exif_read_data($stream);
        fclose($stream);

        return (int) ($exif['Orientation'] ?? 1);
    }

    /**
     * [width, height] of a picture as it is seen (a phone photo turned by its
     * EXIF), or null for what is no picture. No pixel is decoded.
     *
     * @return ?array{0:int,1:int}
     */
    public static function uprightSize(string $bytes): ?array
    {
        $info = @getimagesizefromstring($bytes);
        if ($info === false || $info[0] < 1 || $info[1] < 1) {
            return null;
        }
        $sideways = $info[2] === IMAGETYPE_JPEG && self::orientation($bytes) >= 5;

        return $sideways ? [$info[1], $info[0]] : [$info[0], $info[1]];
    }
}
