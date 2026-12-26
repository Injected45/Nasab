<?php

namespace App\Support;

use App\Models\Person;

/**
 * The part of the tree an account sees (built by TreeScope). A row it sends
 * names no one outside it: a parent or a mother's marriage that is not seen
 * becomes null, so the ceiling stands as the first of the line.
 */
final class ScopeSet
{
    /**
     * @param  array<int, true>  $persons
     * @param  array<int, true>  $marriages
     * @param  list<int>  $above  ids above the ceiling, nearest first, up to كعب
     * @param  list<int>  $mothersElsewhere  women of the scope with children by a husband outside it
     */
    public function __construct(
        public readonly array $persons,
        public readonly array $marriages,
        public readonly ?int $topId,
        public readonly int $topDepth,
        public readonly bool $throughKaab,
        public readonly array $above,
        public readonly array $mothersElsewhere = [],
    ) {}

    public static function nothing(): self
    {
        return new self([], [], null, 0, false, []);
    }

    public function hasPerson(?int $id): bool
    {
        return $id !== null && isset($this->persons[$id]);
    }

    public function hasMarriage(?int $id): bool
    {
        return $id !== null && isset($this->marriages[$id]);
    }

    /** Changes whenever someone enters or leaves the scope. */
    public function hash(): string
    {
        $persons = array_keys($this->persons);
        $marriages = array_keys($this->marriages);
        sort($persons);
        sort($marriages);

        return sha1(implode(',', $persons).'|'.implode(',', $marriages));
    }

    /** Sent with the snapshot and every delta; the app sends `hash` back. */
    public function payload(): array
    {
        return [
            'hash' => $this->hash(),
            'top_id' => $this->topId,
            'top_depth' => $this->topDepth,
            'through_kaab' => $this->throughKaab,
            'above' => $this->above,
            'mothers_elsewhere' => $this->mothersElsewhere,
        ];
    }

    /** A person row (snapshot, delta, card) without links out of the scope. */
    public function row(array $row): array
    {
        foreach (['father_id', 'mother_id'] as $field) {
            if (array_key_exists($field, $row) && ! $this->hasPerson($row[$field])) {
                $row[$field] = null;
            }
        }
        if (array_key_exists('marriage_id', $row) && ! $this->hasMarriage($row['marriage_id'])) {
            $row['marriage_id'] = null;
        }

        return $row;
    }

    /** A copy of the model with the same links cut, for exporters. Never saved. */
    public function model(Person $p): Person
    {
        $copy = clone $p;
        foreach ($this->row(['father_id' => $p->father_id, 'mother_id' => $p->mother_id, 'marriage_id' => $p->marriage_id]) as $field => $value) {
            $copy->setAttribute($field, $value);
        }

        return $copy;
    }
}
