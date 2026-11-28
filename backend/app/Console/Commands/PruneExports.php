<?php

namespace App\Console\Commands;

use App\Jobs\GenerateExport;
use App\Models\Export;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\Storage;

class PruneExports extends Command
{
    protected $signature = 'exports:prune {--hours=24}';

    protected $description = 'Delete generated export files older than the given age.';

    public function handle(): int
    {
        $old = Export::query()->where('created_at', '<', now()->subHours((int) $this->option('hours')))->get();
        foreach ($old as $export) {
            if ($export->path !== null) {
                Storage::disk(GenerateExport::DISK)->delete($export->path);
            }
            $export->delete();
        }
        $this->info("Pruned {$old->count()} exports.");

        return self::SUCCESS;
    }
}
