<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\Person;
use App\Services\TreeScope;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class StatsController extends Controller
{
    /** Aggregate counts only, over the part of the tree the viewer sees. */
    public function locations(Request $request, TreeScope $scopes): JsonResponse
    {
        $scope = $scopes->for($request->user());
        $rows = Person::query()
            ->select(DB::raw("COALESCE(current_place, 'غير محدد') as place"), DB::raw('COUNT(*) as count'))
            ->when($scope !== null, fn ($q) => $q->whereIn('id', array_keys($scope->persons)))
            ->groupBy('place')
            ->orderByDesc('count')
            ->orderBy('place')
            ->get()
            ->map(fn ($r) => ['place' => $r->place, 'count' => (int) $r->count]);

        return response()->json(['data' => $rows]);
    }
}
