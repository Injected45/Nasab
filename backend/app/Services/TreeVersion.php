<?php

namespace App\Services;

use App\Models\Setting;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Facades\DB;

/**
 * Monotonic tree version used for delta sync. bump() locks the counter row
 * until the caller's transaction commits, so versions become visible in
 * order and a client syncing to version N never misses a write numbered < N.
 */
class TreeVersion
{
    public const KEY = 'tree_version';

    /** Deltas from before this version are refused (410): reload the snapshot. */
    public const RESET_KEY = 'tree_reset_version';

    public function resetVersion(): int
    {
        return (int) Setting::get(self::RESET_KEY, 0);
    }

    public function current(): int
    {
        return (int) Setting::get(self::KEY, 0);
    }

    /** Must run inside a DB transaction. */
    public function bump(): int
    {
        if (DB::transactionLevel() === 0) {
            throw new \LogicException('TreeVersion::bump() must run inside a transaction.');
        }
        $row = Setting::query()->lockForUpdate()->find(self::KEY);
        $next = ($row === null ? 0 : (int) $row->value) + 1;
        Setting::put(self::KEY, $next);

        return $next;
    }

    /** Stamp a person/marriage row with a fresh version (caller saves it). */
    public function touch(Model $row): int
    {
        $v = $this->bump();
        $row->setAttribute('tree_version', $v);

        return $v;
    }
}
