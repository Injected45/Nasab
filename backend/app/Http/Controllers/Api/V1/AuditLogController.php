<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\AuditLog;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class AuditLogController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        if (! $request->user()->isSuperAdmin()) {
            abort(403, 'السجل متاح للإدارة العليا فقط.');
        }
        $filters = $request->validate([
            'person_id' => ['nullable', 'integer'],
            'user_id' => ['nullable', 'integer'],
        ]);

        $page = AuditLog::query()
            ->with('user:id,name')
            ->when($filters['person_id'] ?? null, fn ($q, $id) => $q->where('subject_type', 'person')->where('subject_id', $id))
            ->when($filters['user_id'] ?? null, fn ($q, $id) => $q->where('user_id', $id))
            ->orderByDesc('id')
            ->paginate(50);

        return response()->json([
            'data' => $page->getCollection()->map(fn (AuditLog $log) => [
                'id' => $log->id,
                'action' => $log->action,
                'subject_type' => $log->subject_type,
                'subject_id' => $log->subject_id,
                'user' => $log->user ? ['id' => $log->user->id, 'name' => $log->user->name] : null,
                'before' => $log->before,
                'after' => $log->after,
                'created_at' => $log->created_at?->toIso8601String(),
            ]),
            'meta' => ['current_page' => $page->currentPage(), 'last_page' => $page->lastPage()],
        ]);
    }
}
