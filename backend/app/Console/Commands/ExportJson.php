<?php

namespace App\Console\Commands;

use App\Models\Event;
use App\Models\Marriage;
use App\Models\Person;
use Illuminate\Console\Command;

/**
 * Writes the current database in the family-file format that
 * `nasab:import-json` and the DatabaseSeeder read, so local data can be
 * shared with the team through git (export → commit → teammates reseed).
 *
 * Private data (phones, living persons' residence) is left out unless
 * --include-private is given: the default output is meant to be committed.
 * Narration audio and source pictures are not included.
 */
class ExportJson extends Command
{
    protected $signature = 'nasab:export-json
        {path? : Output file (default: database/data/prophet_family.json, the seed file)}
        {--include-private : Also write phones and living persons\' current place}';

    protected $description = 'Export persons, marriages and events to the shared seed/import JSON format.';

    private const VERIFICATION = [
        'documented' => 'documented',
        'oral_tradition' => 'oralTradition',
        'historical_source' => 'historicalSource',
    ];

    private const ORIGIN = [
        'inside' => 'داخل العائلة/القبيلة',
        'outside' => 'من خارج العائلة/القبيلة',
    ];

    public function handle(): int
    {
        $path = $this->argument('path') ?? database_path('data/prophet_family.json');
        $private = (bool) $this->option('include-private');

        $persons = Person::query()->orderBy('id')->get()->map(fn (Person $p) => [
            'id' => $p->id,
            'firstName' => $p->first_name,
            'nickname' => $p->nickname,
            'gender' => $p->gender->value,
            'isAlive' => $p->is_alive,
            'fatherId' => $p->father_id,
            'motherId' => $p->mother_id,
            'marriageId' => $p->marriage_id,
            'birthYear' => $p->birth_year,
            'deathYear' => $p->death_year,
            'birthPlace' => $p->birth_place,
            'currentPlace' => ($private || ! $p->is_alive) ? $p->current_place : null,
            'burialPlace' => $p->burial_place,
            'verification' => self::VERIFICATION[$p->verification->value],
            'verificationSource' => $p->verification_source,
            'isLocked' => $p->is_locked,
            'bio' => $p->bio,
            'phone' => $private ? $p->phone : null,
            'nationalId' => $private ? $p->national_id : null,
            'stage' => $p->stage,
        ])->values();

        $marriages = Marriage::query()->orderBy('id')->get()->map(fn (Marriage $m) => [
            'id' => $m->id,
            'husbandId' => $m->husband_id,
            'wifeId' => $m->wife_id,
            'wifeName' => $m->wife_name,
            'wifeInfo' => $m->wife_info,
            'originType' => self::ORIGIN[$m->origin_type->value],
            'order' => $m->order,
        ])->values();

        $events = Event::query()->orderBy('id')->get()->map(fn (Event $e) => [
            'type' => $e->type->value,
            'title' => $e->title,
            'details' => $e->details,
            'eventDate' => $e->event_date?->toDateString(),
        ])->values();

        $json = json_encode(
            ['persons' => $persons, 'marriages' => $marriages, 'events' => $events],
            JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR,
        );
        if (! is_dir(dirname($path))) {
            mkdir(dirname($path), 0775, true);
        }
        file_put_contents($path, $json."\n");

        $this->info(sprintf(
            'Exported %d persons, %d marriages, %d events to %s%s.',
            $persons->count(),
            $marriages->count(),
            $events->count(),
            $path,
            $private ? ' (INCLUDING private data — do not commit)' : '',
        ));

        return self::SUCCESS;
    }
}
