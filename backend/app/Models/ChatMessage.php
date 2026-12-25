<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Support\Carbon;

/**
 * One message of المحادثات (see the migration for the three rooms).
 *
 * @property int $id
 * @property ?int $author_user_id
 * @property string $author_name
 * @property bool $from_staff
 * @property string $body
 * @property ?int $thread_user_id
 * @property ?int $peer_a
 * @property ?int $peer_b
 * @property ?string $voice_path
 * @property ?int $voice_ms
 * @property ?string $image_path
 * @property ?int $image_w
 * @property ?int $image_h
 * @property ?Carbon $deleted_at
 * @property ?int $deleted_by
 * @property ?Carbon $created_at
 */
class ChatMessage extends Model
{
    public const UPDATED_AT = null;

    protected $fillable = [
        'author_user_id',
        'author_name',
        'from_staff',
        'body',
        'thread_user_id',
        'peer_a',
        'peer_b',
        'voice_path',
        'voice_ms',
        'image_path',
        'image_w',
        'image_h',
        'deleted_at',
        'deleted_by',
    ];

    protected function casts(): array
    {
        return [
            'author_user_id' => 'integer',
            'from_staff' => 'boolean',
            'thread_user_id' => 'integer',
            'peer_a' => 'integer',
            'peer_b' => 'integer',
            'voice_ms' => 'integer',
            'image_w' => 'integer',
            'image_h' => 'integer',
            'deleted_at' => 'datetime',
            'deleted_by' => 'integer',
        ];
    }

    public function threadUser(): BelongsTo
    {
        return $this->belongsTo(User::class, 'thread_user_id');
    }

    /** 'hall' | 'board' | 'direct': said by the row, never guessed by a reader. */
    public function room(): string
    {
        return $this->peer_a !== null ? 'direct' : ($this->thread_user_id !== null ? 'board' : 'hall');
    }
}
