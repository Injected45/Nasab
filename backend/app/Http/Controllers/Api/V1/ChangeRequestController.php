<?php

namespace App\Http\Controllers\Api\V1;

use App\Enums\ChangeRequestStatus;
use App\Http\Controllers\Controller;
use App\Http\Resources\ChangeRequestResource;
use App\Models\ChangeRequest;
use App\Services\ChangeRequestReviewer;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\AnonymousResourceCollection;
use Illuminate\Validation\Rule;

class ChangeRequestController extends Controller
{
    public function __construct(private readonly ChangeRequestReviewer $reviewer) {}

    public function index(Request $request): AnonymousResourceCollection
    {
        $list = $this->scoped($request)->with('requester')->orderBy('id')->paginate(50);

        return ChangeRequestResource::collection($list);
    }

    public function count(Request $request): JsonResponse
    {
        return response()->json(['count' => $this->scoped($request)->count()]);
    }

    public function approve(Request $request, int $id): JsonResponse
    {
        $this->authorizeReview($request);
        [$cr, $warning, $marriageId] = $this->reviewer->approve($request->user(), $id);

        return response()->json([
            ...(new ChangeRequestResource($cr->load('requester')))->toArray($request),
            // A wife's request makes or changes a marriage, not a person.
            'resulting_marriage_id' => $marriageId,
            'warning' => $warning,
            'message' => 'تم اعتماد الطلب وإضافته للشجرة.',
        ]);
    }

    public function reject(Request $request, int $id): JsonResponse
    {
        $this->authorizeReview($request);
        $note = $request->validate(['note' => ['nullable', 'string', 'max:500']])['note'] ?? null;
        $cr = $this->reviewer->reject($request->user(), $id, $note);

        return response()->json([
            ...(new ChangeRequestResource($cr->load('requester')))->toArray($request),
            'message' => 'تم رفض الطلب.',
        ]);
    }

    /** Approvers see everything (or only theirs with mine=1); others only their own. */
    private function scoped(Request $request): Builder
    {
        $request->validate([
            'status' => ['nullable', Rule::enum(ChangeRequestStatus::class)],
            'mine' => ['nullable', 'boolean'],
        ]);
        $user = $request->user();
        $query = ChangeRequest::query();
        if (! $user->role->capabilities()['approve'] || $request->boolean('mine')) {
            $query->where('requested_by', $user->id);
        }
        if ($request->filled('status')) {
            $query->where('status', $request->query('status'));
        }

        return $query;
    }

    private function authorizeReview(Request $request): void
    {
        if (! $request->user()->role->capabilities()['approve']) {
            abort(403, 'الاعتماد متاح للإدارة العليا فقط.');
        }
    }
}
