<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class AuditLog extends Model
{
    public const UPDATED_AT = null;

    protected $guarded = ['id'];

    protected function casts(): array
    {
        return ['before' => 'array', 'after' => 'array', 'subject_id' => 'integer'];
    }

    private const NOT_FIELDS = ['id', 'version', 'tree_version', 'updated_by', 'created_by', 'deleted_at'];

    /** @return list<string> the names of the fields an update changed, never their values */
    public function changedFields(): array
    {
        if ($this->before === null || $this->after === null) {
            return [];
        }

        return array_values(array_filter(
            array_keys($this->after),
            fn (string $k) => ! in_array($k, self::NOT_FIELDS, true) && ($this->before[$k] ?? null) != $this->after[$k],
        ));
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }
}
