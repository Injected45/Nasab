<?php

namespace App\Services;

use App\Enums\Role;
use App\Http\Middleware\Idempotency;
use App\Models\ChatMessage;
use App\Models\User;
use App\Support\Pictures;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Illuminate\Validation\ValidationException;

/**
 * المحادثات: who reads and writes which room. Ported from the chat of the
 * العدايل app (its send/delete/clear rules and messages), on this server.
 *
 * - المجلس (hall): every account reads and writes it.
 * - مراسلة الإدارة (board): a subscriber writes only in his own thread; the
 *   super admins read and answer every thread.
 * - محادثة خاصة (direct): between two subscribers only, and only they read it.
 *   The super admin never reads it.
 *
 * Chat is not the tree: nothing here touches TreeVersion.
 */
class Chat
{
    public const DISK = 'narrations';

    public const MAX_BODY = 1000;

    public const MAX_VOICE_MS = 60000;

    public const PER_MINUTE = 20;

    public const VOICE_EXTENSIONS = ['m4a', 'aac', 'mp4', 'mp3', 'ogg', 'opus', 'webm', 'wav'];

    /** A picture (owner, 2026-12-25), with its light copies ([Pictures]). */
    public const IMAGE_EXTENSIONS = ['jpg', 'jpeg', 'png', 'webp'];

    public const ONE_FILE = 'أرسل الصورة وحدها أو المقطع وحده.';

    /** A room is read in pages of at most this many messages. */
    public const PAGE = 200;

    // Every 404 of the API answers «العنصر غير موجود.» (bootstrap/app.php).
    public const NOT_FOUND = 'العنصر غير موجود.';

    public const NO_ACCOUNT = 'الحساب غير موجود.';

    public const DIRECT_ONLY = 'المحادثة الثنائية بين المشتركين وحدهم.';

    public const ADMIN_ONLY = 'مسح المحادثات متاح للإدارة العليا فقط.';

    public function __construct(private readonly AuditLogger $audit) {}

    /** Every message $user may read, in all rooms. */
    public function visible(User $user): Builder
    {
        return ChatMessage::query()->where(function (Builder $q) use ($user) {
            $q->where(fn (Builder $hall) => $hall->whereNull('thread_user_id')->whereNull('peer_a'))
                ->orWhere(fn (Builder $board) => $user->isSuperAdmin()
                    ? $board->whereNotNull('thread_user_id')
                    : $board->where('thread_user_id', $user->id))
                ->orWhere('peer_a', $user->id)
                ->orWhere('peer_b', $user->id);
        });
    }

    /** The messages of one room, refused when $user is not a side of it. */
    public function room(User $user, string $room, ?int $with): Builder
    {
        return match ($room) {
            'board' => ChatMessage::query()->where('thread_user_id', $this->boardThread($user, $with, false)),
            'direct' => $this->pairQuery(ChatMessage::query(), $this->pair($user, $with, false)),
            default => ChatMessage::query()->whereNull('thread_user_id')->whereNull('peer_a'),
        };
    }

    public function send(User $user, string $room, ?int $with, ?string $body, ?UploadedFile $voice, ?int $voiceMs, ?UploadedFile $image = null): ChatMessage
    {
        $target = match ($room) {
            'board' => ['thread_user_id' => $this->boardThread($user, $with, true)],
            'direct' => array_combine(['peer_a', 'peer_b'], $this->pair($user, $with, true)),
            default => [],
        };

        $body = trim((string) $body);
        if ($body === '' && $voice === null && $image === null) {
            throw ValidationException::withMessages(['body' => 'الرسالة فارغة.']);
        }
        if ($voice !== null && $image !== null) {
            throw ValidationException::withMessages(['image' => self::ONE_FILE]);
        }
        if (mb_strlen($body) > self::MAX_BODY) {
            throw ValidationException::withMessages(['body' => 'الرسالة أطول من 1000 حرف.']);
        }
        if ($voice !== null && ($voiceMs === null || $voiceMs < 1 || $voiceMs > self::MAX_VOICE_MS)) {
            throw ValidationException::withMessages(['voice_ms' => 'مدة المقطع غير مقبولة.']);
        }
        $recent = ChatMessage::query()->where('author_user_id', $user->id)
            ->where('created_at', '>=', now()->subMinute())->count();
        if ($recent >= self::PER_MINUTE) {
            abort(429, 'أرسلت رسائل كثيرة في وقت قصير، انتظر قليلاً.');
        }

        $path = null;
        if ($voice !== null) {
            $ext = strtolower($voice->getClientOriginalExtension());
            if (! in_array($ext, self::VOICE_EXTENSIONS, true)) {
                $ext = 'm4a';
            }
            $path = $voice->storeAs('chat/'.$user->id, Str::uuid().'.'.$ext, self::DISK);
            if ($path === false) {
                abort(500, 'تعذر حفظ المقطع.');
            }
        }

        $picture = null;
        $size = null;
        if ($image !== null) {
            $size = Pictures::uprightSize((string) file_get_contents($image->getRealPath()));
            if ($size === null) {
                throw ValidationException::withMessages(['image' => 'تعذرت قراءة الصورة.']);
            }
            $ext = strtolower((string) $image->guessExtension());
            $picture = $image->storeAs('chat/'.$user->id, Str::uuid().'.'.(in_array($ext, self::IMAGE_EXTENSIONS, true) ? $ext : 'jpg'), self::DISK);
            if ($picture === false) {
                abort(500, 'تعذر حفظ الصورة.');
            }
        }

        try {
            $message = DB::transaction(fn () => ChatMessage::query()->create([
                ...$target,
                'author_user_id' => $user->id,
                'author_name' => $user->name,
                'from_staff' => $user->isSuperAdmin(),
                'body' => $body,
                'voice_path' => $path,
                'voice_ms' => $path === null ? null : $voiceMs,
                'image_path' => $picture,
                'image_w' => $size === null ? null : min($size[0], 65535),
                'image_h' => $size === null ? null : min($size[1], 65535),
            ]));
        } catch (\Throwable $e) {
            if ($path !== null) {
                Storage::disk(self::DISK)->delete($path);
            }
            if ($picture !== null) {
                Pictures::delete($picture);
            }
            throw $e;
        }
        // The light copies, once the write is final: what the others download.
        if ($picture !== null) {
            DB::afterCommit(fn () => Pictures::prepare($picture));
        }

        return $message;
    }

    /** A message $user may read, or 404. */
    public function find(User $user, int $id): ChatMessage
    {
        $message = $this->visible($user)->whereKey($id)->first();
        abort_if($message === null, 404, self::NOT_FOUND);

        return $message;
    }

    /**
     * The author deletes his own message; a super admin deletes any message of
     * المجلس or of a board thread, never one between two subscribers. What is
     * left is a tombstone: no words, no recording, its place in the room.
     */
    public function delete(User $user, ChatMessage $message): ChatMessage
    {
        $this->assertDeletable($user, $message);
        if ($message->deleted_at !== null) {
            return $message;
        }

        return DB::transaction(function () use ($user, $message) {
            $this->tombstone($user, $message);
            $this->forgetWords([$message->id]);

            return $message;
        });
    }

    /** All or nothing: one message he may not delete refuses them all. */
    public function deleteMany(User $user, array $ids): int
    {
        $ids = array_values(array_unique(array_map('intval', $ids)));
        $found = $this->visible($user)->whereKey($ids)->get();
        if ($found->count() !== count($ids)) {
            abort(404, self::NOT_FOUND);
        }
        $found->each(fn (ChatMessage $m) => $this->assertDeletable($user, $m));

        return DB::transaction(function () use ($user, $found) {
            $gone = [];
            foreach ($found as $message) {
                if ($message->deleted_at === null) {
                    $this->tombstone($user, $message);
                    $gone[] = $message->id;
                }
            }
            $this->forgetWords($gone);

            return count($gone);
        });
    }

    /** مسح المحادثة: every message of one board thread, for good. */
    public function clearThread(User $user, int $threadUserId): int
    {
        abort_unless($user->isSuperAdmin(), 403, self::ADMIN_ONLY);

        return $this->clear($user, ChatMessage::query()->where('thread_user_id', $threadUserId), $threadUserId);
    }

    /** مسح كل الرسائل الخاصة: every board thread; never المجلس or a direct conversation. */
    public function clearAll(User $user): int
    {
        abort_unless($user->isSuperAdmin(), 403, self::ADMIN_ONLY);

        return $this->clear($user, ChatMessage::query()->whereNotNull('thread_user_id'), null);
    }

    /**
     * The board's inbox: one row per subscriber who has a thread, newest first.
     * A subscriber gets his own thread only.
     *
     * @return list<array<string,mixed>>
     */
    public function boardThreads(User $user): array
    {
        $rows = ChatMessage::query()->whereNotNull('thread_user_id')
            ->when(! $user->isSuperAdmin(), fn (Builder $q) => $q->where('thread_user_id', $user->id))
            ->selectRaw('thread_user_id, count(*) as messages, max(id) as last_id')
            ->groupBy('thread_user_id')->orderByDesc('last_id')->get();
        $lasts = ChatMessage::query()->whereKey($rows->pluck('last_id'))->get()->keyBy('id');
        $names = User::query()->whereKey($rows->pluck('thread_user_id'))->pluck('name', 'id');

        return $rows->map(function ($row) use ($lasts, $names) {
            $last = $lasts[$row->last_id];

            return [
                'user_id' => (int) $row->thread_user_id,
                'name' => (string) ($names[$row->thread_user_id] ?? ''),
                'messages' => (int) $row->messages,
                ...self::lastOf($last),
                'last_from_staff' => (bool) $last->from_staff,
            ];
        })->values()->all();
    }

    /**
     * His conversations with other subscribers, newest first.
     *
     * @return list<array<string,mixed>>
     */
    public function directThreads(User $user): array
    {
        if ($user->isSuperAdmin()) {
            return [];
        }
        $rows = $this->pairQuery(ChatMessage::query(), null, $user->id)
            ->selectRaw('peer_a, peer_b, count(*) as messages, max(id) as last_id')
            ->groupBy('peer_a', 'peer_b')->orderByDesc('last_id')->get();
        $others = $rows->map(fn ($r) => (int) ($r->peer_a === $user->id ? $r->peer_b : $r->peer_a));
        $lasts = ChatMessage::query()->whereKey($rows->pluck('last_id'))->get()->keyBy('id');
        $names = User::query()->whereKey($others)->pluck('name', 'id');

        return $rows->values()->map(function ($row, $i) use ($others, $lasts, $names, $user) {
            $last = $lasts[$row->last_id];

            return [
                'user_id' => $others[$i],
                'name' => (string) ($names[$others[$i]] ?? ''),
                'messages' => (int) $row->messages,
                ...self::lastOf($last),
                'last_mine' => $last->author_user_id === $user->id,
            ];
        })->all();
    }

    /**
     * The subscribers he can write to: active accounts that are not a super
     * admin, himself left out. Names only.
     *
     * @return list<array{id:int,name:string}>
     */
    public function peers(User $user): array
    {
        return User::query()->where('is_active', true)->where('role', '!=', Role::SuperAdmin->value)
            ->whereKeyNot($user->id)->orderBy('name')->get(['id', 'name'])
            ->map(fn (User $u) => ['id' => $u->id, 'name' => (string) $u->name])->all();
    }

    /**
     * What waits for him since the marks his device keeps: in all, in المجلس,
     * per board thread and per subscriber he talks to. His own messages and
     * deleted ones never count.
     *
     * @param  array<int,int>  $board  thread user id => last read message id
     * @param  array<int,int>  $direct  other subscriber's id => last read message id
     * @return array<string,mixed>
     */
    public function unread(User $user, int $read, int $hall, array $board, array $direct): array
    {
        $waiting = fn () => $this->visible($user)->whereNull('deleted_at')
            ->where(fn (Builder $q) => $q->whereNull('author_user_id')->orWhere('author_user_id', '!=', $user->id));

        $newest = $waiting()->where('id', '>', $read)->orderByDesc('id')->first();

        $boardCounts = [];
        // No floor from the marks: a thread with no mark yet counts from its start.
        $boardRows = $waiting()->whereNotNull('thread_user_id')
            ->orderByDesc('id')->limit(500)->get(['id', 'thread_user_id']);
        foreach ($boardRows as $row) {
            if ($row->id > ($board[$row->thread_user_id] ?? 0)) {
                $boardCounts[$row->thread_user_id] = ($boardCounts[$row->thread_user_id] ?? 0) + 1;
            }
        }

        $directCounts = [];
        $directRows = $this->pairQuery($waiting(), null, $user->id)
            ->orderByDesc('id')->limit(500)->get(['id', 'peer_a', 'peer_b']);
        foreach ($directRows as $row) {
            $other = $row->peer_a === $user->id ? $row->peer_b : $row->peer_a;
            if ($row->id > ($direct[$other] ?? 0)) {
                $directCounts[$other] = ($directCounts[$other] ?? 0) + 1;
            }
        }

        return [
            'count' => $waiting()->where('id', '>', $read)->limit(100)->pluck('id')->count(),
            'newest' => $newest,
            'newest_id' => (int) ($this->visible($user)->max('id') ?? 0),
            'hall' => $waiting()->whereNull('thread_user_id')->whereNull('peer_a')
                ->where('id', '>', $hall)->limit(100)->pluck('id')->count(),
            'board' => (object) $boardCounts,
            'direct' => (object) $directCounts,
        ];
    }

    /** The thread a board message goes to or is read from. */
    private function boardThread(User $user, ?int $with, bool $writing): int
    {
        if (! $user->isSuperAdmin()) {
            if ($with !== null && $with !== $user->id) {
                abort(403, 'لا يمكنك قراءة محادثة غيرك أو الكتابة فيها.');
            }

            return $user->id;
        }
        if ($with === null) {
            throw ValidationException::withMessages(['with' => self::NO_ACCOUNT]);
        }
        if ($writing) {
            $this->subscriber($with);
        }

        return $with;
    }

    /** @return array{0:int,1:int} the pair, sorted */
    private function pair(User $user, ?int $with, bool $writing): array
    {
        if ($user->isSuperAdmin()) {
            abort(403, self::DIRECT_ONLY);
        }
        if ($with === null) {
            throw ValidationException::withMessages(['with' => self::NO_ACCOUNT]);
        }
        if ($with === $user->id) {
            throw ValidationException::withMessages(['with' => 'لا يمكنك مراسلة نفسك.']);
        }
        if ($writing) {
            $this->subscriber($with);
        }

        return [min($user->id, $with), max($user->id, $with)];
    }

    /** An active account that is not a super admin. */
    private function subscriber(int $id): User
    {
        $other = User::query()->whereKey($id)->where('is_active', true)->first();
        if ($other === null) {
            throw ValidationException::withMessages(['with' => self::NO_ACCOUNT]);
        }
        if ($other->isSuperAdmin()) {
            throw ValidationException::withMessages(['with' => self::DIRECT_ONLY]);
        }

        return $other;
    }

    /** @param  ?array{0:int,1:int}  $pair */
    private function pairQuery(Builder $query, ?array $pair, ?int $side = null): Builder
    {
        if ($pair !== null) {
            return $query->where('peer_a', $pair[0])->where('peer_b', $pair[1]);
        }

        return $query->whereNotNull('peer_a')->where(fn (Builder $q) => $q->where('peer_a', $side)->orWhere('peer_b', $side));
    }

    private function assertDeletable(User $user, ChatMessage $message): void
    {
        $own = $message->author_user_id !== null && $message->author_user_id === $user->id;
        if (! $own && ! ($user->isSuperAdmin() && $message->room() !== 'direct')) {
            abort(403, 'لا يمكنك حذف رسالة غيرك.');
        }
    }

    private function tombstone(User $user, ChatMessage $message): void
    {
        $path = $message->voice_path;
        $picture = $message->image_path;
        $message->forceFill([
            'body' => '',
            'voice_path' => null,
            'voice_ms' => null,
            'image_path' => null,
            'image_w' => null,
            'image_h' => null,
            'deleted_at' => now(),
            'deleted_by' => $user->id,
        ])->save();
        $this->audit->log($user, 'chat.deleted', 'chat_message', $message->id);
        $this->deleteWhenSaved(array_filter([$path]), array_filter([$picture]));
    }

    private function clear(User $user, Builder $query, ?int $threadUserId): int
    {
        return DB::transaction(function () use ($user, $query, $threadUserId) {
            $paths = (clone $query)->whereNotNull('voice_path')->pluck('voice_path')->all();
            $pictures = (clone $query)->whereNotNull('image_path')->pluck('image_path')->all();
            $this->forgetWords((clone $query)->pluck('id')->all());
            $n = $query->delete();
            $this->audit->log($user, 'chat.cleared', 'chat_thread', $threadUserId, null, ['messages' => $n]);
            $this->deleteWhenSaved($paths, $pictures);

            return $n;
        });
    }

    /** The words also leave the saved answer of the write that sent them. */
    private function forgetWords(array $ids): void
    {
        Idempotency::rewrite('api/v1/chat/messages', array_map('intval', $ids), [
            'body' => '',
            'deleted' => true,
            'has_voice' => false,
            'voice_ms' => null,
            'has_image' => false,
            'image_w' => null,
            'image_h' => null,
            'image_url' => null,
            'image_thumb_url' => null,
        ]);
    }

    /**
     * Not before the write is final: a keyed one commits after the controller
     * returns. [pictures] go with their light copies.
     */
    private function deleteWhenSaved(array $paths, array $pictures = []): void
    {
        if ($paths !== []) {
            DB::afterCommit(fn () => Storage::disk(self::DISK)->delete(array_values($paths)));
        }
        foreach ($pictures as $picture) {
            DB::afterCommit(fn () => Pictures::delete($picture));
        }
    }

    /** @return array<string,mixed> */
    private static function lastOf(ChatMessage $last): array
    {
        $deleted = $last->deleted_at !== null;

        return [
            'last_body' => $deleted ? '' : $last->body,
            'last_voice' => ! $deleted && $last->voice_path !== null,
            'last_image' => ! $deleted && $last->image_path !== null,
            'last_deleted' => $deleted,
            'last_id' => $last->id,
            'last_at' => $last->created_at?->toIso8601String(),
        ];
    }

    /** @return Collection<int,ChatMessage> */
    public function page(Builder $room, ?int $from): Collection
    {
        if ($from !== null) {
            return $room->where('id', '>=', $from)->orderBy('id')->limit(500)->get();
        }

        return $room->orderByDesc('id')->limit(self::PAGE)->get()->reverse()->values();
    }
}
