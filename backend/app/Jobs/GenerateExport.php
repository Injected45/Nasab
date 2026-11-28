<?php

namespace App\Jobs;

use App\Models\Export;
use App\Models\Marriage;
use App\Models\Person;
use App\Services\GedcomExporter;
use App\Services\JsonExporter;
use App\Support\SensitiveFields;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Foundation\Queue\Queueable;
use Illuminate\Support\Facades\Storage;

/** Builds an export file for its requester, with that user's privacy. */
class GenerateExport implements ShouldQueue
{
    use Queueable;

    public const DISK = 'exports';

    public int $tries = 1;

    public function __construct(public readonly int $exportId) {}

    public function handle(JsonExporter $json, GedcomExporter $gedcom): void
    {
        $export = Export::query()->findOrFail($this->exportId);
        try {
            $user = \App\Models\User::query()->findOrFail($export->user_id);
            // A long-lived worker must not reuse another request's memo.
            SensitiveFields::flush();
            $sensitive = SensitiveFields::visibleTo($user);
            $persons = Person::query()->get();

            [$content, $ext] = $export->format === 'gedcom'
                ? [$gedcom->export($persons, Marriage::query()->get(), $sensitive), 'ged']
                : [$json->export($persons, $sensitive), 'json'];

            $path = "exports/{$export->id}.{$ext}";
            Storage::disk(self::DISK)->put($path, $content);
            $export->update(['status' => 'done', 'path' => $path, 'include_sensitive' => $sensitive]);
        } catch (\Throwable $e) {
            $export->update(['status' => 'failed', 'error' => $e->getMessage()]);
            report($e);
        }
    }
}
