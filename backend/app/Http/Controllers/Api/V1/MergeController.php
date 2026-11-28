<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Resources\PersonResource;
use App\Models\Person;
use App\Services\MergeService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Gate;
use Illuminate\Validation\Rule;

class MergeController extends Controller
{
    public function __invoke(Request $request, Person $person, MergeService $merger): JsonResponse
    {
        Gate::authorize('merge', Person::class);
        $data = $request->validate([
            'target_id' => ['required', 'integer', Rule::exists('persons', 'id')->whereNull('deleted_at')],
        ]);

        $kept = $merger->merge($request->user(), $person, Person::query()->findOrFail($data['target_id']));

        return response()->json([
            'message' => 'تم دمج السجل المكرر ونقل كافة التفرعات بنجاح.',
            'target' => (new PersonResource($kept))->toArray($request),
        ]);
    }
}
