<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Resources\DocumentResource;
use App\Models\Document;
use App\Services\AuditLogger;
use App\Support\Pictures;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\AnonymousResourceCollection;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;
use Symfony\Component\HttpFoundation\Response;

/**
 * «الوثائق والمصادر» (owner, 2026-12-24): pictures of the family's documents
 * (a family tree written by hand, a deed, a letter) that every member reads,
 * each naming the persons it tells of. Only the super admin adds, edits and
 * deletes them. Files sit on the narrations disk, under `documents/`.
 *
 * Every account reads every document, whatever part of the tree it sees: the
 * picture cannot be cut to his part. Only the names it is linked to are cut.
 */
class DocumentController extends Controller
{
    public const DISK = NarrationController::DISK;

    public const ADMIN_ONLY = 'إضافة الوثائق وتعديلها للإدارة العليا فقط.';

    /** As many as a device keeps. */
    public const LIST = 300;

    public function __construct(private readonly AuditLogger $audit) {}

    public function index(): AnonymousResourceCollection
    {
        return DocumentResource::collection(self::list());
    }

    /** Newest first. */
    public static function list()
    {
        return Document::query()->with('persons:id,deleted_at')->orderByDesc('id')->limit(self::LIST)->get();
    }

    public function store(Request $request): JsonResponse
    {
        $this->authorizeAdmin($request);
        $data = $request->validate([
            'file' => ['required', 'file', 'mimes:jpg,jpeg,png,webp', 'max:20480'],
            ...self::rules(),
        ], self::messages());

        $path = $request->file('file')->store('documents', self::DISK);
        try {
            $document = DB::transaction(function () use ($request, $data, $path) {
                $d = Document::query()->create([
                    'title' => $data['title'],
                    'note' => $data['note'] ?? null,
                    'path' => $path,
                    'created_by' => $request->user()->id,
                ]);
                $d->persons()->sync($data['person_ids'] ?? []);
                $this->audit->log($request->user(), 'document.created', $d, after: ['title' => $d->title]);

                return $d;
            });
        } catch (\Throwable $e) {
            Pictures::delete($path);
            throw $e;
        }
        // The light copies for reading and for the lists, once the write is final.
        DB::afterCommit(fn () => Pictures::prepare($path));

        return (new DocumentResource($document->load('persons:id,deleted_at')))->response()->setStatusCode(201);
    }

    public function update(Request $request, Document $document): DocumentResource
    {
        $this->authorizeAdmin($request);
        $data = $request->validate(array_map(fn (array $r) => ['sometimes', ...$r], self::rules()), self::messages());

        DB::transaction(function () use ($request, $document, $data) {
            $before = ['title' => $document->title];
            $document->fill(collect($data)->only(['title', 'note'])->all())->save();
            if (array_key_exists('person_ids', $data)) {
                $document->persons()->sync($data['person_ids'] ?? []);
            }
            $this->audit->log($request->user(), 'document.updated', $document, before: $before, after: ['title' => $document->title]);
        });

        return new DocumentResource($document->fresh()->load('persons:id,deleted_at'));
    }

    public function destroy(Request $request, Document $document): JsonResponse
    {
        $this->authorizeAdmin($request);
        DB::transaction(function () use ($request, $document) {
            $document->delete();
            $this->audit->log($request->user(), 'document.deleted', $document, before: ['title' => $document->title]);
        });
        // Not before the write is final: a keyed one commits after this returns.
        DB::afterCommit(fn () => Pictures::delete($document->path));

        return response()->json(['message' => 'تم حذف الوثيقة.']);
    }

    /**
     * The picture for the signed-in app, which keeps it for use offline:
     * `?size=thumb` for the lists, `original` as it was uploaded, else the
     * reading copy ([Pictures]).
     */
    public function file(Request $request, Document $document): Response
    {
        return NarrationController::send(Pictures::pathFor($document->path, Pictures::size($request->query('size'))));
    }

    /** Reached through a temporary signed URL (route middleware `signed`): the web. */
    public function stream(Request $request, Document $document): Response
    {
        return Pictures::stream($document->path, Pictures::size($request->query('size')));
    }

    private static function rules(): array
    {
        return [
            'title' => ['required', 'string', 'max:150'],
            'note' => ['nullable', 'string', 'max:2000'],
            'person_ids' => ['nullable', 'array', 'max:200'],
            'person_ids.*' => ['integer', 'distinct', Rule::exists('persons', 'id')->whereNull('deleted_at')],
        ];
    }

    private static function messages(): array
    {
        return [
            'title.required' => 'اكتب عنوان الوثيقة.',
            'title.max' => 'عنوان الوثيقة لا يزيد على 150 حرفاً.',
            'note.max' => 'النبذة لا تزيد على 2000 حرف.',
            'file.required' => 'اختر صورة الوثيقة.',
            'file.mimes' => 'الوثيقة صورة: JPG أو PNG أو WEBP.',
            'file.max' => 'الصورة أكبر من 20 ميغابايت. اختر صورة أصغر.',
            'person_ids.*.exists' => 'أحد الأسماء المختارة لم يعد في الشجرة.',
        ];
    }

    private function authorizeAdmin(Request $request): void
    {
        abort_unless($request->user()->isSuperAdmin(), 403, self::ADMIN_ONLY);
    }
}
