<?php

namespace App\Services;

use App\Models\Person;
use App\Models\User;
use App\Support\ScopeSet;
use Illuminate\Support\Facades\DB;

/**
 * Which part of the tree an account may see (owner, 2026-12-21): everything,
 * or its own line from the linked person up to a chosen ancestor (the
 * ceiling) and the whole offspring of one of that line (view_branch_person_id,
 * owner 2026-12-22): his own by default, his father's to open his brothers and
 * their branches, his grandfather's for his uncles and theirs, and so on up to
 * the ceiling. Nothing beside them, and no wives of an ancestor above that
 * branch but the one the line passes through.
 *
 * Every read path filters through here. Whatever is missing (no linked
 * person, a deleted one, a ceiling no longer above him) narrows the view,
 * never widens it.
 */
class TreeScope
{
    /** Null: the whole tree. */
    public function for(?User $user): ?ScopeSet
    {
        if ($user !== null && ($user->isSuperAdmin() || $user->view_scope !== 'line')) {
            return null;
        }
        $rows = DB::table('persons')->whereNull('deleted_at')
            ->get(['id', 'father_id', 'mother_id', 'marriage_id', 'first_name'])
            ->keyBy('id');
        $self = $user?->linked_person_id;
        if ($self === null || ! $rows->has($self)) {
            return ScopeSet::nothing();
        }

        $parent = fn (int $id): ?int => ($p = $rows->get($id)) ? ($p->father_id ?? $p->mother_id) : null;
        $chainOf = function (int $id) use ($parent, $rows): array {
            $chain = [];
            for ($at = $id; $at !== null && $rows->has($at) && ! in_array($at, $chain, true); $at = $parent($at)) {
                $chain[] = $at;
            }

            return $chain;
        };

        // The line: the person, then each parent up to the ceiling. A ceiling
        // that is not above him (moved, merged away) leaves him alone.
        $full = $chainOf($self);
        $at = array_search($user->view_root_person_id, $full, true);
        $line = $at === false ? [$self] : array_slice($full, 0, $at + 1);

        // The branch he sees whole: his own, or that of one of his line up to
        // the ceiling (his father: his brothers and theirs; his grandfather:
        // his uncles and theirs). One not on that line leaves him his own.
        $wide = array_search($user->view_branch_person_id, $line, true);
        $root = $wide === false ? $self : $line[$wide];

        // Its descendants, through the father or a mother recorded alone.
        $children = [];
        foreach ($rows as $p) {
            if (($up = $p->father_id ?? $p->mother_id) !== null) {
                $children[$up][] = $p->id;
            }
        }
        $own = [$root => true];
        for ($queue = [$root]; $queue !== [];) {
            foreach ($children[array_pop($queue)] ?? [] as $c) {
                if (! isset($own[$c])) {
                    $own[$c] = true;
                    $queue[] = $c;
                }
            }
        }

        $couples = DB::table('marriages')->whereNull('deleted_at')->get(['id', 'husband_id', 'wife_id'])->keyBy('id');
        // The line as the app draws it (Genealogy.lineFromRoot): through his
        // mother to the Prophet ﷺ, then the Prophet's fathers (owner: «إلى
        // برعاص ومنها إلى رسول الله ﷺ إلى كعب»). It joins when the ceiling is on it.
        $drawn = $this->throughProphet($self, $rows, $couples, $chainOf);
        $at = array_search($user->view_root_person_id, $drawn, true);
        $lineSet = array_fill_keys($line, true) + ($at === false || $line === [$self] ? [] : array_fill_keys(array_slice($drawn, 0, $at + 1), true));

        $persons = $own + $lineSet;
        // All the marriages in the branch he sees whole (so a half-brother
        // keeps his mother); of an ancestor above it only the one his line
        // comes through (his own marriage, whose husband is in the line too).
        $marriages = [];
        foreach ($couples as $id => $m) {
            if (isset($own[$m->husband_id])) {
                $marriages[$id] = true;
            }
        }
        foreach (array_keys($lineSet) as $id) {
            $m = $rows->get($id)->marriage_id;
            if ($m !== null && isset($lineSet[$couples->get($m)?->husband_id ?? -1])) {
                $marriages[$m] = true;
            }
        }

        // What the app needs to count generations and to know the living lines
        // above the ceiling, without their names: ids only, up to كعب.
        $top = end($line);
        $aboveAll = array_slice($chainOf($top), 1);
        $kaab = null;
        foreach ([$top, ...$aboveAll] as $i => $id) {
            $p = $rows->get($id);
            if ($p->first_name === 'كعب' && $p->father_id !== null && $rows->get($p->father_id)?->first_name === 'لؤي') {
                $kaab = $i;
                break;
            }
        }
        $above = $kaab === null ? $aboveAll : array_slice($aboveAll, 0, $kaab);

        // A daughter married outside the part has children the app cannot see:
        // it is told so by her id alone, or it would show her line as ended
        // (Genealogy.endedLines; owner, 2026-12-26).
        $elsewhere = [];
        foreach ($rows as $p) {
            $wife = $couples->get($p->marriage_id)?->wife_id;
            if ($wife !== null && isset($persons[$wife]) && ! isset($persons[$p->id])) {
                $elsewhere[$wife] = true;
            }
        }
        $elsewhere = array_keys($elsewhere);
        sort($elsewhere);

        return new ScopeSet(
            persons: $persons,
            marriages: $marriages,
            topId: $top,
            topDepth: $kaab ?? count($aboveAll),
            throughKaab: $kaab !== null,
            above: $above,
            mothersElsewhere: $elsewhere,
        );
    }

    /**
     * [$self, …, the Prophet ﷺ, his fathers…]: the shortest way up through
     * fathers and mothers (the mother, or the wife of his parents' marriage),
     * father first, as Genealogy.pathToProphet takes it. Empty when he does
     * not descend from the Prophet.
     *
     * @return list<int>
     */
    private function throughProphet(int $self, $rows, $couples, callable $chainOf): array
    {
        $person = fn (?int $id) => $id === null ? null : $rows->get($id);
        $isProphet = function (int $id) use ($person): bool {
            $p = $person($id);
            $father = $person($p?->father_id);

            return $p?->first_name === 'محمد' && $father?->first_name === 'عبدالله'
                && $person($father->father_id)?->first_name === 'عبدالمطلب';
        };
        if ($isProphet($self)) {
            return [];
        }
        $from = [$self => null];
        $frontier = [$self];
        for ($depth = 0; $depth < 80 && $frontier !== []; $depth++) {
            $next = [];
            foreach ($frontier as $at) {
                $p = $person($at);
                $mother = $p->mother_id ?? ($p->marriage_id === null ? null : $couples->get($p->marriage_id)?->wife_id);
                foreach ([$p->father_id, $mother] as $up) {
                    if ($up === null || ! $rows->has($up) || array_key_exists($up, $from)) {
                        continue;
                    }
                    $from[$up] = $at;
                    if ($isProphet($up)) {
                        $path = []; // [$self, …, $at]
                        for ($x = $at; $x !== null; $x = $from[$x]) {
                            array_unshift($path, $x);
                        }

                        return [...$path, ...$chainOf($up)];
                    }
                    $next[] = $up;
                }
            }
            $frontier = $next;
        }

        return [];
    }

    /** Whether $user may see person $id. */
    public function sees(?User $user, ?int $id): bool
    {
        $scope = $this->for($user);

        return $scope === null || $scope->hasPerson($id);
    }

    /** Persons of the scope as models, ready for an exporter. */
    public function persons(?ScopeSet $scope): \Illuminate\Support\Collection
    {
        $persons = Person::query()->orderBy('id')->get();

        return $scope === null ? $persons : $persons
            ->filter(fn (Person $p) => $scope->hasPerson($p->id))
            ->map(fn (Person $p) => $scope->model($p))
            ->values();
    }
}
