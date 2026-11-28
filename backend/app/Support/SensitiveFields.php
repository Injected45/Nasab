<?php

namespace App\Support;

use App\Models\Setting;
use App\Models\User;

/**
 * Who may see phones and living persons' current place. The setting is
 * memoized per request because snapshots render thousands of persons.
 */
final class SensitiveFields
{
    private static ?bool $hideForMembers = null;

    public static function visibleTo(?User $user): bool
    {
        if ($user === null) {
            return false;
        }
        if ($user->role->capabilities()['view_sensitive']) {
            return true;
        }
        self::$hideForMembers ??= (bool) Setting::get('hide_sensitive_for_members', true);

        return ! self::$hideForMembers;
    }

    /** Call after the setting changes (and between tests). */
    public static function flush(): void
    {
        self::$hideForMembers = null;
    }

    /** @return list<string> field names stripped for this viewer on this person. */
    public static function maskedFor(?User $user, object $person, bool $includePhone): array
    {
        if (self::visibleTo($user)) {
            return [];
        }
        // phone and national_id travel only on the full person card.
        $masked = $includePhone ? ['phone', 'national_id'] : [];
        if ($person->is_alive) {
            $masked[] = 'current_place';
        }

        return $masked;
    }
}
