<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/**
 * A subscriber's suggestion to the administration («مقترحاتي»).
 *
 * @property int $id
 * @property int $user_id
 * @property string $title
 * @property string $body
 * @property string $status new, read or done
 * @property string|null $reply
 */
class Suggestion extends Model
{
    public const STATUSES = ['new', 'read', 'done'];

    protected $guarded = ['id'];

    protected function casts(): array
    {
        return [
            'user_id' => 'integer',
            'replied_at' => 'datetime',
            'read_at' => 'datetime',
            'done_at' => 'datetime',
        ];
    }

    public function author(): BelongsTo
    {
        return $this->belongsTo(User::class, 'user_id');
    }
}
