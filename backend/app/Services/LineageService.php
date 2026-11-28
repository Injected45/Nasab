<?php

namespace App\Services;

use Illuminate\Support\Facades\DB;

/**
 * Server-side lineage queries, kept in parity with
 * nasab_app/lib/domain/genealogy.dart (same fixtures, same expectations).
 */
class LineageService
{
    private const MAX_DEPTH = 500;

    /**
     * @return list<int> the person first, then each parent up to the root: the
     *  father, or the mother for a child recorded under her alone.
     */
    public function ancestorIds(int $personId): array
    {
        $rows = DB::select(
            'WITH RECURSIVE chain (id, parent_id, depth, path) AS (
                SELECT id, COALESCE(father_id, mother_id), 0, CAST(id AS CHAR(4000))
                FROM persons WHERE id = ? AND deleted_at IS NULL
                UNION ALL
                SELECT p.id, COALESCE(p.father_id, p.mother_id), c.depth + 1, CONCAT(c.path, \',\', p.id)
                FROM persons p JOIN chain c ON p.id = c.parent_id
                WHERE p.deleted_at IS NULL
                  AND c.depth < ?
                  AND FIND_IN_SET(p.id, c.path) = 0
            )
            SELECT id FROM chain ORDER BY depth',
            [$personId, self::MAX_DEPTH],
        );

        return array_map(fn ($r) => (int) $r->id, $rows);
    }

    public function isUnder(int $personId, int $ancestorId): bool
    {
        return in_array($ancestorId, $this->ancestorIds($personId), true);
    }

    /** True when making $newFatherId the father of $personId would loop. */
    public function wouldCreateCycle(int $personId, ?int $newFatherId): bool
    {
        if ($newFatherId === null) {
            return false;
        }

        return $newFatherId === $personId || $this->isUnder($newFatherId, $personId);
    }
}
