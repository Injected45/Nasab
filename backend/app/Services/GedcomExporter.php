<?php

namespace App\Services;

use App\Models\Marriage;
use App\Models\Person;
use Illuminate\Support\Collection;

/**
 * GEDCOM 5.5.1, ported from exportGedcom() in
 * nasab_app/lib/domain/exporters.dart. One FAM per marriage; children
 * whose marriage is unknown get a synthetic family keyed on the father.
 * Living persons' residence is omitted unless the viewer may see it.
 */
class GedcomExporter
{
    /**
     * @param  Collection<int, Person>  $persons
     * @param  Collection<int, Marriage>  $marriages
     */
    public function export(Collection $persons, Collection $marriages, bool $includeSensitive = true): string
    {
        $persons = $persons->sortBy('id')->values();
        $marriages = $marriages->sortBy('id')->values();
        $lines = [
            '0 HEAD', '1 SOUR NASAB_BARAAS', '2 NAME نسب برعاص', '1 GEDC', '2 VERS 5.5.1',
            '2 FORM LINEAGE-LINKED', '1 CHAR UTF-8', '1 LANG Arabic',
        ];

        $byMarriage = $marriages->keyBy('id');
        $famKey = function (Person $p) use ($byMarriage): ?string {
            if ($p->father_id === null) {
                return null;
            }
            $m = $byMarriage->get($p->marriage_id);

            return ($m !== null && $m->husband_id === $p->father_id) ? 'M'.$m->id : 'D'.$p->father_id;
        };

        /** @var array<string, array{husband:int, children:list<int>}> $families */
        $families = [];
        foreach ($marriages as $m) {
            $families['M'.$m->id] = ['husband' => $m->husband_id, 'children' => []];
        }
        foreach ($persons as $p) {
            $k = $famKey($p);
            if ($k === null) {
                continue;
            }
            $families[$k] ??= ['husband' => $p->father_id, 'children' => []];
            $families[$k]['children'][] = $p->id;
        }
        $famIndex = array_flip(array_keys($families));
        $ids = $persons->pluck('id')->flip();
        $fam = fn (string $k) => '@F'.($famIndex[$k] + 1).'@';

        foreach ($persons as $p) {
            $lines[] = "0 @I{$p->id}@ INDI";
            $lines[] = '1 NAME '.self::line($p->first_name);
            $lines[] = '1 SEX '.($p->gender->value === 'male' ? 'M' : 'F');
            if ($p->nickname !== null) {
                $lines[] = '1 NICK '.self::line($p->nickname);
            }
            if ($p->birth_year !== null || $p->birth_place !== null) {
                $lines[] = '1 BIRT';
                if ($p->birth_year !== null) {
                    $lines[] = '2 DATE '.self::year($p->birth_year);
                }
                if ($p->birth_place !== null) {
                    $lines[] = '2 PLAC '.self::line($p->birth_place);
                }
            }
            if (! $p->is_alive) {
                $lines[] = '1 DEAT Y';
                if ($p->death_year !== null) {
                    $lines[] = '2 DATE '.self::year($p->death_year);
                }
            }
            if ($p->burial_place !== null) {
                $lines[] = '1 BURI';
                $lines[] = '2 PLAC '.self::line($p->burial_place);
            }
            if ($p->current_place !== null && ($includeSensitive || ! $p->is_alive)) {
                $lines[] = '1 RESI';
                $lines[] = '2 PLAC '.self::line($p->current_place);
            }
            if ($p->bio !== null) {
                $lines[] = '1 NOTE '.self::line($p->bio);
            }
            $k = $famKey($p);
            if ($k !== null) {
                $lines[] = '1 FAMC '.$fam($k);
            }
            foreach ($families as $key => $f) {
                if ($f['husband'] === $p->id) {
                    $lines[] = '1 FAMS '.$fam($key);
                }
            }
        }

        foreach ($families as $key => $f) {
            $lines[] = '0 '.$fam($key).' FAM';
            if ($ids->has($f['husband'])) {
                $lines[] = "1 HUSB @I{$f['husband']}@";
            }
            foreach ($f['children'] as $c) {
                $lines[] = "1 CHIL @I{$c}@";
            }
        }

        $lines[] = '0 TRLR';

        return implode("\n", $lines)."\n";
    }

    private static function year(int $y): string
    {
        return $y < 0 ? (-$y).' B.C.' : (string) $y;
    }

    /** GEDCOM values are single-line. */
    private static function line(string $value): string
    {
        return trim(preg_replace('/\s*\R\s*/u', ' ', $value));
    }
}
