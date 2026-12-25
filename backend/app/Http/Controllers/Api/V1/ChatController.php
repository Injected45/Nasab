<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Resources\ChatMessageResource;
use App\Models\ChatMessage;
use App\Services\Chat;
use App\Support\Pictures;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Facades\URL;
use Illuminate\Validation\Rule;
use Symfony\Component\HttpFoundation\Response;

/** المحادثات: the rules live in [Chat]; this only reads the request. */
class ChatController extends Controller
{
    private const ROOMS = ['hall', 'board', 'direct'];

    /**
     * What a voice clip may be, by its contents (not its name). Android's
     * recorder writes an "isom" MP4 and Chrome a WebM, which read as video/*.
     */
    private const VOICE_TYPES = 'audio/mpeg,audio/mp3,audio/mp4,audio/x-m4a,audio/m4a,audio/aac,audio/x-aac,'
        .'audio/x-hx-aac-adts,audio/ogg,audio/opus,application/ogg,audio/wav,audio/x-wav,audio/vnd.wave,'
        .'audio/webm,video/webm,video/mp4';

    /** Served as recorded, never re-guessed by the browser. */
    private const SERVE = ['X-Content-Type-Options' => 'nosniff'];

    public function __construct(private readonly Chat $chat) {}

    /** One room: the newest page, or everything from `from` on (the polling cursor). */
    public function index(Request $request): JsonResponse
    {
        $data = $request->validate([
            'room' => ['nullable', Rule::in(self::ROOMS)],
            'with' => ['nullable', 'integer'],
            'from' => ['nullable', 'integer', 'min:0'],
        ]);
        $room = $this->chat->room($request->user(), $data['room'] ?? 'hall', self::int($data['with'] ?? null));
        $messages = $this->chat->page($room->with('threadUser:id,name'), self::int($data['from'] ?? null));

        return response()->json(['data' => ChatMessageResource::collection($messages)->resolve($request)]);
    }

    public function store(Request $request): JsonResponse
    {
        $data = $request->validate([
            'room' => ['required', Rule::in(self::ROOMS)],
            'with' => ['nullable', 'integer'],
            'body' => ['nullable', 'string'],
            'voice' => ['nullable', 'file', 'mimetypes:'.self::VOICE_TYPES, 'max:5120'],
            'voice_ms' => ['nullable', 'integer'],
            'image' => ['nullable', 'file', 'mimes:'.implode(',', Chat::IMAGE_EXTENSIONS), 'max:15360'],
        ], [
            'room.required' => 'الرسالة فارغة.',
            'voice.max' => 'المقطع أكبر من المسموح.',
            'image.max' => 'الصورة أكبر من 15 ميغابايت. اختر صورة أصغر.',
            'image.mimes' => 'الصورة: JPG أو PNG أو WEBP.',
            'image.file' => 'تعذرت قراءة الصورة.',
            'image.uploaded' => 'الصورة أكبر من 15 ميغابايت. اختر صورة أصغر.',
        ], ['voice' => 'المقطع', 'image' => 'الصورة']);
        $message = $this->chat->send(
            $request->user(),
            $data['room'],
            self::int($data['with'] ?? null),
            $data['body'] ?? null,
            $request->file('voice'),
            self::int($data['voice_ms'] ?? null),
            $request->file('image'),
        );

        return (new ChatMessageResource($message->load('threadUser:id,name')))->response()->setStatusCode(201);
    }

    public function destroy(Request $request, int $message): JsonResponse
    {
        $found = $this->chat->find($request->user(), $message);

        return (new ChatMessageResource($this->chat->delete($request->user(), $found)->load('threadUser:id,name')))->response();
    }

    public function destroyMany(Request $request): JsonResponse
    {
        $data = $request->validate([
            'ids' => ['required', 'array', 'min:1', 'max:'.Chat::PAGE],
            'ids.*' => ['integer'],
        ]);

        return response()->json(['deleted' => $this->chat->deleteMany($request->user(), $data['ids'])]);
    }

    public function clearThread(Request $request, int $user): JsonResponse
    {
        return response()->json(['deleted' => $this->chat->clearThread($request->user(), $user)]);
    }

    public function clearAll(Request $request): JsonResponse
    {
        return response()->json(['deleted' => $this->chat->clearAll($request->user())]);
    }

    public function board(Request $request): JsonResponse
    {
        return response()->json(['data' => $this->chat->boardThreads($request->user())]);
    }

    public function direct(Request $request): JsonResponse
    {
        return response()->json(['data' => $this->chat->directThreads($request->user())]);
    }

    public function peers(Request $request): JsonResponse
    {
        return response()->json(['data' => $this->chat->peers($request->user())]);
    }

    /**
     * What waits for him, against the marks his device keeps:
     * `read`, `hall`, and `board`/`direct` as "id:mark,id:mark".
     */
    public function unread(Request $request): JsonResponse
    {
        $user = $request->user();
        $out = $this->chat->unread(
            $user,
            max(0, (int) $request->query('read', 0)),
            max(0, (int) $request->query('hall', 0)),
            self::marks($request->query('board')),
            self::marks($request->query('direct')),
        );
        $out['newest'] = $out['newest'] === null ? null
            : (new ChatMessageResource($out['newest']->load('threadUser:id,name')))->resolve($request);

        return response()->json($out);
    }

    /** The recording itself, for the app to keep (it plays offline after). */
    public function voice(Request $request, int $message): Response
    {
        $found = $this->chat->find($request->user(), $message);
        abort_if($found->voice_path === null, 404, Chat::NOT_FOUND);
        $disk = Storage::disk(Chat::DISK);
        abort_unless($disk->exists($found->voice_path), 404, Chat::NOT_FOUND);

        return $disk->response($found->voice_path, null, self::SERVE);
    }

    /** A link that plays it for 30 minutes (the web version cannot keep files). */
    public function voiceUrl(Request $request, int $message): JsonResponse
    {
        $found = $this->chat->find($request->user(), $message);
        abort_if($found->voice_path === null, 404, Chat::NOT_FOUND);

        return response()->json([
            'url' => URL::temporarySignedRoute('chat.voice', now()->addMinutes(30), ['message' => $found->id]),
        ]);
    }

    /** Reached through a temporary signed URL (route middleware `signed`). */
    public function stream(int $message): Response
    {
        $found = ChatMessage::query()->find($message);
        abort_if($found === null || $found->voice_path === null, 404, Chat::NOT_FOUND);
        $disk = Storage::disk(Chat::DISK);
        abort_unless($disk->exists($found->voice_path), 404, Chat::NOT_FOUND);

        if (config('filesystems.disks.'.Chat::DISK.'.driver') === 'local') {
            return response()->file($disk->path($found->voice_path), self::SERVE);
        }

        return redirect()->away($disk->temporaryUrl($found->voice_path, now()->addMinutes(30)));
    }

    /**
     * The picture of a message, for the app to keep (it shows offline after):
     * `?size=thumb` for the bubble, `original` as it was sent, else the reading
     * copy ([Pictures]).
     */
    public function image(Request $request, int $message): Response
    {
        $found = $this->chat->find($request->user(), $message);
        abort_if($found->image_path === null, 404, Chat::NOT_FOUND);
        $disk = Storage::disk(Chat::DISK);
        abort_unless($disk->exists($found->image_path), 404, Chat::NOT_FOUND);
        $file = Pictures::pathFor($found->image_path, Pictures::size($request->query('size')));

        return $disk->response($file, null, self::SERVE);
    }

    /** Reached through the signed links of the message (route middleware `signed`): the web. */
    public function imageStream(Request $request, int $message): Response
    {
        $found = ChatMessage::query()->find($message);
        abort_if($found === null || $found->image_path === null, 404, Chat::NOT_FOUND);

        return Pictures::stream($found->image_path, Pictures::size($request->query('size')));
    }

    /** @return array<int,int> */
    private static function marks(mixed $raw): array
    {
        $out = [];
        foreach (explode(',', is_string($raw) ? $raw : '') as $pair) {
            [$id, $mark] = array_pad(explode(':', $pair, 2), 2, null);
            if (ctype_digit((string) $id) && ctype_digit((string) $mark)) {
                $out[(int) $id] = (int) $mark;
            }
        }

        return $out;
    }

    private static function int(mixed $value): ?int
    {
        return $value === null || $value === '' ? null : (int) $value;
    }
}
