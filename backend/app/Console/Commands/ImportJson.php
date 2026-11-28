<?php

namespace App\Console\Commands;

use App\Services\FamilyImporter;
use Illuminate\Console\Command;

class ImportJson extends Command
{
    protected $signature = 'nasab:import-json {path : A family file in the app export format}';

    protected $description = 'Import persons and marriages from a JSON family file (all-or-nothing).';

    public function handle(FamilyImporter $importer): int
    {
        $path = $this->argument('path');
        if (! is_file($path)) {
            $this->error("File not found: $path");

            return self::FAILURE;
        }
        try {
            $data = json_decode(file_get_contents($path), true, 512, JSON_THROW_ON_ERROR);
            $result = $importer->import($data);
        } catch (\JsonException $e) {
            $this->error('Invalid JSON: '.$e->getMessage());

            return self::FAILURE;
        } catch (\InvalidArgumentException $e) {
            $this->error('Nothing imported: '.$e->getMessage());

            return self::FAILURE;
        }

        $this->info(sprintf(
            'Imported %d persons, %d marriages and %d events (%s).',
            $result['persons'],
            $result['marriages'],
            $result['events'],
            $result['kept_ids'] ? 'original ids kept' : 'ids remapped',
        ));

        return self::SUCCESS;
    }
}
