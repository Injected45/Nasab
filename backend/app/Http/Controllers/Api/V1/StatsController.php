<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\Person;
use Illuminate\Http\JsonResponse;
use Illuminate\Support\Facades\DB;

class StatsController extends Controller
{
    /** Aggregate counts only, so they are safe for every viewer. */
    public function locations(): JsonResponse
    {
        $rows = Person::query()
            ->select(DB::raw("COALESCE(current_place, 'غير محدد') as place"), DB::raw('COUNT(*) as count'))
            ->groupBy('place')
            ->orderByDesc('count')
            ->orderBy('place')
            ->get()
            ->map(fn ($r) => ['place' => $r->place, 'count' => (int) $r->count]);

        return response()->json(['data' => $rows]);
    }
}
