<?php

namespace App\Http\Resources;

use App\Models\ChatMessage;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * One message as a reader sees it. The author's account id is not sent: the
 * server says `mine` instead, and a deleted message arrives with no words and
 * no recording rather than with something the app is trusted to hide.
 *
 * @mixin ChatMessage
 */
class ChatMessageResource extends JsonResource
{
    public function toArray(Request $request): array
    {
        $me = $request->user()?->id;
        $deleted = $this->deleted_at !== null;
        $room = $this->room();

        return [
            'id' => $this->id,
            'room' => $room,
            'author_name' => $this->author_name,
            'from_staff' => (bool) $this->from_staff,
            'mine' => $me !== null && $this->author_user_id === $me,
            'body' => $deleted ? '' : $this->body,
            'deleted' => $deleted,
            'created_at' => $this->created_at?->toIso8601String(),
            'thread_user_id' => $this->thread_user_id,
            'thread_name' => $room === 'board' ? (string) ($this->threadUser?->name ?? '') : '',
            // The other side of a direct conversation, as this reader sees it.
            'peer_id' => $room === 'direct' ? ($this->peer_a === $me ? $this->peer_b : $this->peer_a) : null,
            // For a super admin only: whose thread a tap on a subscriber's message opens.
            'author_id' => $request->user()?->isSuperAdmin() && ! $this->from_staff ? $this->author_user_id : null,
            'has_voice' => ! $deleted && $this->voice_path !== null,
            'voice_ms' => $deleted || $this->voice_path === null ? null : $this->voice_ms,
        ];
    }
}
