<?php

namespace App\Http\Controllers\Api\V1;

use App\Enums\EventType;
use App\Enums\Role;
use App\Http\Controllers\Controller;
use App\Http\Resources\EventResource;
use App\Models\Event;
use App\Models\User;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\AnonymousResourceCollection;
use Illuminate\Http\Response;
use Illuminate\Validation\Rule;

class EventController extends Controller
{
    public function index(): AnonymousResourceCollection
    {
        return EventResource::collection(
            Event::query()->with('author')->orderByDesc('created_at')->orderByDesc('id')->paginate(20)
        );
    }

    public function store(Request $request): \Illuminate\Http\JsonResponse
    {
        if (in_array($request->user()->role, [Role::Member, Role::Viewer], true)) {
            abort(403, 'نشر الإشعارات متاح للمشرفين والإدارة.');
        }
        $data = $request->validate([
            'type' => ['required', Rule::enum(EventType::class)],
            'title' => ['required', 'string', 'max:150'],
            'details' => ['nullable', 'string', 'max:2000'],
            'event_date' => ['nullable', 'date'],
        ], ['title.required' => 'يرجى كتابة عنوان للإشعار.']);

        $event = Event::query()->create([...$data, 'created_by' => $request->user()->id]);

        return (new EventResource($event->load('author')))->response()->setStatusCode(201);
    }

    public function destroy(Request $request, Event $event): Response
    {
        if (! self::canDelete($request->user(), $event)) {
            abort(403, 'حذف الإشعار متاح لكاتبه والإدارة.');
        }
        $event->delete();

        return response()->noContent();
    }

    public static function canDelete(User $user, Event $event): bool
    {
        return $user->isSuperAdmin() || $event->created_by === $user->id;
    }
}
