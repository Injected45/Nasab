<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Resources\SuggestionResource;
use App\Models\Suggestion;
use App\Models\User;
use Illuminate\Database\Eloquent\Collection;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\AnonymousResourceCollection;
use Illuminate\Validation\Rule;

/**
 * «مقترحاتي» and «مقترحات الأعضاء» (owner, 2026-12-23). Anyone signed in sends
 * a title and a suggestion; he reads his own, a super admin reads them all,
 * marks them read or followed up, and may answer in writing. Letters are
 * counted as the app counts them (code points).
 */
class SuggestionController extends Controller
{
    public const MAX_TITLE = 30;

    public const MAX_BODY = 400;

    public const MAX_REPLY = 400;

    /** As many as a device keeps. */
    private const LIST = 500;

    public function index(Request $request): AnonymousResourceCollection
    {
        return SuggestionResource::collection(self::listFor($request->user()));
    }

    /** A super admin: every suggestion. Anyone else: his own. Newest first. */
    public static function listFor(User $user): Collection
    {
        return Suggestion::query()
            ->with('author:id,name')
            ->when(! $user->isSuperAdmin(), fn ($q) => $q->where('user_id', $user->id))
            ->orderByDesc('id')
            ->limit(self::LIST)
            ->get();
    }

    public function store(Request $request): JsonResponse
    {
        $data = $request->validate([
            'title' => ['required', 'string', 'max:'.self::MAX_TITLE],
            'body' => ['required', 'string', 'max:'.self::MAX_BODY],
        ], [
            'title.required' => 'اكتب عنوان المقترح.',
            'title.max' => 'عنوان المقترح لا يزيد على 30 حرفاً.',
            'body.required' => 'اكتب المقترح.',
            'body.max' => 'المقترح لا يزيد على 400 حرف.',
        ]);

        $suggestion = Suggestion::query()->create([...$data, 'user_id' => $request->user()->id, 'status' => 'new']);

        return (new SuggestionResource($suggestion->load('author:id,name')))->response()->setStatusCode(201);
    }

    /**
     * Whatever the administration does with it means it was read. Followed up
     * stays followed up; an empty reply takes the reply away.
     */
    public function update(Request $request, Suggestion $suggestion): SuggestionResource
    {
        if (! $request->user()->isSuperAdmin()) {
            abort(403, 'متابعة المقترحات للإدارة العليا فقط.');
        }
        $data = $request->validate([
            'status' => ['sometimes', Rule::in(['read', 'done'])],
            'reply' => ['sometimes', 'nullable', 'string', 'max:'.self::MAX_REPLY],
        ], [
            'status.in' => 'حالة المقترح غير صحيحة.',
            'reply.max' => 'الرد لا يزيد على 400 حرف.',
        ]);

        $now = now();
        $suggestion->read_at ??= $now;
        if ($suggestion->status === 'new') {
            $suggestion->status = 'read';
        }
        if (($data['status'] ?? null) === 'done' && $suggestion->status !== 'done') {
            $suggestion->status = 'done';
            $suggestion->done_at = $now;
        }
        if (array_key_exists('reply', $data)) {
            $reply = trim((string) $data['reply']);
            $suggestion->reply = $reply === '' ? null : $reply;
            if ($suggestion->isDirty('reply')) {
                $suggestion->replied_at = $suggestion->reply === null ? null : $now;
            }
        }
        $suggestion->save();

        return new SuggestionResource($suggestion->load('author:id,name'));
    }
}
