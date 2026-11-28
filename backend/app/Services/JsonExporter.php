<?php

namespace App\Services;

use App\Models\Person;
use Illuminate\Support\Collection;

/** Port of exportJson() from nasab_app/lib/domain/exporters.dart. */
class JsonExporter
{
    public const MASK = 'محجوب للخصوصية';

    /** @param Collection<int, Person> $persons */
    public function export(Collection $persons, bool $includeSensitive): string
    {
        $payload = [
            'app' => 'نسب برعاص',
            'exportedAt' => now()->toIso8601String(),
            'format' => 'JSON',
            'totalPersons' => $persons->count(),
            'data' => $persons->sortBy('id')->values()->map(fn (Person $p) => [
                'id' => $p->id,
                'name' => $p->first_name,
                'nickname' => $p->nickname,
                'fatherId' => $p->father_id,
                'marriageId' => $p->marriage_id,
                'birthYear' => $p->birth_year,
                'deathYear' => $p->death_year,
                'currentPlace' => ($includeSensitive || ! $p->is_alive) ? $p->current_place : self::MASK,
                'verification' => $p->verification->value,
                'phone' => $includeSensitive ? $p->phone : self::MASK,
            ])->all(),
        ];

        return json_encode($payload, JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR);
    }
}
