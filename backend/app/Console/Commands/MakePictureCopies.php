<?php

namespace App\Console\Commands;

use App\Models\Document;
use App\Models\PersonImage;
use App\Support\Pictures;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\Storage;

/**
 * Makes the light copies ([Pictures]) of the pictures uploaded before them, so
 * that no member waits for one to be made. Safe to run again: it makes only
 * what is missing, and never touches an original.
 */
class MakePictureCopies extends Command
{
    protected $signature = 'nasab:pictures';

    protected $description = 'Make the reading copies and thumbnails of the source pictures and documents.';

    public function handle(): int
    {
        $disk = Storage::disk(Pictures::DISK);
        $paths = PersonImage::query()->pluck('path')->merge(Document::query()->pluck('path'));
        $made = $kept = 0;
        foreach ($paths as $path) {
            if (! $disk->exists($path)) {
                $this->warn("missing: {$path}");

                continue;
            }
            Pictures::prepare($path);
            $copies = [Pictures::copyPath($path, Pictures::VIEW), Pictures::copyPath($path, Pictures::THUMB)];
            if (collect($copies)->every(fn ($c) => $disk->exists($c))) {
                $made++;
                $this->line(sprintf('%s: %d KB → %d KB, %d KB', $path, $disk->size($path) / 1024, $disk->size($copies[0]) / 1024, $disk->size($copies[1]) / 1024));
            } else {
                $kept++;
                $this->warn("no copy (served as it is): {$path}");
            }
        }
        $this->info("Pictures with copies: {$made}; without: {$kept}.");

        return self::SUCCESS;
    }
}
