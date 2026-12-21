<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Requests\StorePersonRequest;
use App\Http\Requests\UpdatePersonRequest;
use App\Http\Resources\PersonLiteResource;
use App\Http\Resources\PersonResource;
use App\Models\ChangeRequest;
use App\Models\Person;
use App\Services\BranchService;
use App\Services\PersonPermissions;
use App\Services\PersonWriter;
use App\Services\TreeScope;
use App\Support\ArabicNormalizer;
use App\Support\SensitiveFields;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class PersonController extends Controller
{
    public function __construct(private readonly PersonWriter $writer, private readonly TreeScope $scopes) {}

    public function show(Request $request, int $id): JsonResponse|PersonResource
    {
        $person = Person::withTrashed()->find($id);
        $scope = $this->scopes->for($request->user());
        if ($person === null || $person->trashed()) {
            $into = $person?->merged_into_id;

            return response()->json([
                'message' => 'هذا السجل لم يعد موجوداً (ربما تم دمجه).',
                'merged_into_id' => $scope === null || $scope->hasPerson($into) ? $into : null,
            ], 404);
        }
        if ($scope !== null && ! $scope->hasPerson($person->id)) {
            abort(403, PersonPermissions::OUT_OF_SIGHT);
        }

        return new PersonResource($person);
    }

    public function search(Request $request): JsonResponse
    {
        $q = ArabicNormalizer::normalize((string) $request->query('q', ''));
        $scope = $this->scopes->for($request->user());
        if ($q === '') {
            return response()->json(['data' => []]);
        }
        $like = '%'.addcslashes($q, '%_\\').'%';
        $canSeePlaces = SensitiveFields::visibleTo($request->user());

        $results = Person::query()
            ->where(function ($w) use ($like, $canSeePlaces) {
                $w->where('first_name_normalized', 'like', $like)
                    ->orWhere('nickname_normalized', 'like', $like)
                    ->orWhere(function ($place) use ($like, $canSeePlaces) {
                        $place->where('current_place', 'like', $like);
                        if (! $canSeePlaces) {
                            $place->where('is_alive', false);
                        }
                    });
            })
            ->when($scope !== null, fn ($w) => $w->whereIn('id', array_keys($scope->persons)))
            ->orderBy('id')
            ->limit(30)
            ->get();
        $rows = PersonLiteResource::collection($results)->toArray($request);

        return response()->json(['data' => $scope === null ? $rows : array_map(fn (array $r) => $scope->row($r), $rows)]);
    }

    public function store(StorePersonRequest $request): JsonResponse
    {
        $result = $this->writer->create($request->user(), $request->validated());

        return $result instanceof ChangeRequest
            ? self::queued($result, 'تم إرسال الطلب إلى قائمة الاعتماد المركزي.')
            : (new PersonResource($result))->response()->setStatusCode(201);
    }

    public function update(UpdatePersonRequest $request, Person $person): JsonResponse|PersonResource
    {
        $result = $this->writer->update($request->user(), $person, $request->changes(), (int) $request->input('version'));

        return $result instanceof ChangeRequest
            ? self::queued($result, 'تم إرسال التعديل إلى قائمة الاعتماد المركزي.')
            : new PersonResource($result);
    }

    /** POST /persons/{child}/father — extend the tree upwards (super admin). */
    public function addFather(Request $request, Person $person, BranchService $branches): JsonResponse
    {
        if (! $request->user()->isSuperAdmin()) {
            abort(403, 'إضافة الأب الأعلى من صلاحية المشرف العام فقط.');
        }
        $data = $request->validate([
            'first_name' => ['required', 'string', 'max:80'],
            'nickname' => ['nullable', 'string', 'max:120'],
        ], ['first_name.required' => 'يرجى إدخال الاسم.']);

        $father = $branches->addFather($request->user(), $person, trim($data['first_name']), $data['nickname'] ?? null);

        return response()->json([
            ...(new PersonResource($father))->toArray($request),
            'message' => "تمت إضافة {$father->first_name} أبًا لـ {$person->first_name}.",
        ], 201);
    }

    /** DELETE /persons/{id} — the person and the whole branch (super admin). */
    public function destroy(Request $request, Person $person, BranchService $branches): JsonResponse
    {
        if (! $request->user()->isSuperAdmin()) {
            abort(403, 'حذف الأسماء من صلاحية المشرف العام فقط.');
        }
        $known = $request->validate([
            'known' => ['sometimes', 'array'],
            'known.*' => ['integer'],
        ])['known'] ?? null;
        $count = $branches->deleteBranch($request->user(), $person, $known);

        return response()->json([
            'deleted' => $count,
            'message' => $count === 1
                ? 'تم حذف الاسم وكل بياناته.'
                // Same wording as the app: the total number deleted.
                : 'تم حذف الاسم وذريته ('.$count.') وكل بياناتهم.',
        ]);
    }

    private static function queued(ChangeRequest $cr, string $message): JsonResponse
    {
        return response()->json([
            'change_request' => ['id' => $cr->id, 'status' => $cr->status->value],
            'message' => $message,
        ], 202);
    }
}
