<?php

namespace App\Http\Resources;

use App\Models\ChatMessage;
use App\Support\Pictures;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * One message as a reader sees it (words, a recording or a picture). The author's account id is not sent: the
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
            // A picture: its size as seen, and for the web (which keeps no
            // files) links to its reading copy and its thumbnail ([Pictures]).
            ...$this->picture($deleted),
        ];
    }

    /** @return array<string,mixed> */
    private function picture(bool $deleted): array
    {
        $has = ! $deleted && $this->image_path !== null;

        return [
            'has_image' => $has,
            'image_w' => $has ? $this->image_w : null,
            'image_h' => $has ? $this->image_h : null,
            'image_url' => $has ? Pictures::link('chat.image', ['message' => $this->id]) : null,
            'image_thumb_url' => $has ? Pictures::link('chat.image', ['message' => $this->id], Pictures::THUMB) : null,
        ];
    }
}
