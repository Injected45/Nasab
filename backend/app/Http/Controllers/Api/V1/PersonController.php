<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Requests\StorePersonRequest;
use App\Http\Requests\UpdatePersonRequest;
use App\Http\Resources\PersonLiteResource;
use App\Http\Resources\PersonResource;
use App\Models\ChangeRequest;
use App\Models\Person;
use App\Services\PersonWriter;
use App\Support\ArabicNormalizer;
use App\Support\SensitiveFields;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\AnonymousResourceCollection;

class PersonController extends Controller
{
    public function __construct(private readonly PersonWriter $writer) {}

    public function show(Request $request, int $id): JsonResponse|PersonResource
    {
        $person = Person::withTrashed()->find($id);
        if ($person === null || $person->trashed()) {
            return response()->json([
                'message' => 'هذا السجل لم يعد موجوداً (ربما تم دمجه).',
                'merged_into_id' => $person?->merged_into_id,
            ], 404);
        }

        return new PersonResource($person);
    }

    public function search(Request $request): AnonymousResourceCollection
    {
        $q = ArabicNormalizer::normalize((string) $request->query('q', ''));
        if ($q === '') {
            return PersonLiteResource::collection(collect());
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
            ->orderBy('id')
            ->limit(30)
            ->get();

        return PersonLiteResource::collection($results);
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

    private static function queued(ChangeRequest $cr, string $message): JsonResponse
    {
        return response()->json([
            'change_request' => ['id' => $cr->id, 'status' => $cr->status->value],
            'message' => $message,
        ], 202);
    }
}
