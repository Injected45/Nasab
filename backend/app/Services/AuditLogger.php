<?php

namespace App\Services;

use App\Models\AuditLog;
use App\Models\User;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Arr;
use Illuminate\Support\Str;

/** Writes one audit row per mutation. Secrets are never stored. */
class AuditLogger
{
    private const SECRET_KEYS = ['password', 'remember_token'];

    private const NOISE_KEYS = ['first_name_normalized', 'nickname_normalized', 'updated_at', 'created_at', 'tree_reset_version'];

    public function log(?User $user, string $action, Model|string $subject, ?int $subjectId = null, ?array $before = null, ?array $after = null): AuditLog
    {
        $type = is_string($subject) ? $subject : Str::snake(class_basename($subject));
        $id = $subjectId ?? ($subject instanceof Model ? $subject->getKey() : null);

        return AuditLog::query()->create([
            'user_id' => $user?->id,
            'action' => $action,
            'subject_type' => $type,
            'subject_id' => $id,
            'before' => self::clean($before),
            'after' => self::clean($after),
            'ip' => request()?->ip(),
        ]);
    }

    private static function clean(?array $data): ?array
    {
        return $data === null ? null : Arr::except($data, [...self::SECRET_KEYS, ...self::NOISE_KEYS]);
    }
}
