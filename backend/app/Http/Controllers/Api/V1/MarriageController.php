<?php

namespace App\Http\Controllers\Api\V1;

use App\Enums\OriginType;
use App\Http\Controllers\Controller;
use App\Http\Resources\MarriageResource;
use App\Models\ChangeRequest;
use App\Models\Marriage;
use App\Models\Person;
use App\Services\MarriageWriter;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;

/** A member's wife becomes a request for approval (202), as his children do. */
class MarriageController extends Controller
{
    public function __construct(private readonly MarriageWriter $writer) {}

    public function store(Request $request, Person $person): JsonResponse
    {
        $data = $request->validate([
            'wife_name' => ['required', 'string', 'max:150'],
            'wife_info' => ['nullable', 'string', 'max:2000'],
            'origin_type' => ['required', Rule::enum(OriginType::class)],
            'wife_id' => ['nullable', 'integer', Rule::exists('persons', 'id')->whereNull('deleted_at')],
        ]);
        $result = $this->writer->create($request->user(), $person, $data);

        return $result instanceof ChangeRequest
            ? self::queued($result, 'تم إرسال الطلب إلى قائمة الاعتماد المركزي.')
            : (new MarriageResource($result))->response()->setStatusCode(201);
    }

    /** Links (or unlinks) the wife's own record, renames her, or edits what is written about her. */
    public function update(Request $request, Marriage $marriage): JsonResponse
    {
        $data = $request->validate([
            'version' => ['required', 'integer', 'min:1'],
            'wife_name' => ['sometimes', 'required', 'string', 'max:150'],
            'wife_info' => ['sometimes', 'nullable', 'string', 'max:2000'],
            'wife_id' => ['sometimes', 'nullable', 'integer', Rule::exists('persons', 'id')->whereNull('deleted_at')],
        ]);
        $version = $data['version'];
        unset($data['version']);
        $result = $this->writer->update($request->user(), $marriage, $data, $version);

        return $result instanceof ChangeRequest
            ? self::queued($result, 'تم إرسال التعديل إلى قائمة الاعتماد المركزي.')
            : (new MarriageResource($result))->response();
    }

    /** A wife with no children (super admin); her own record goes with her when it was hers alone. */
    public function destroy(Request $request, Marriage $marriage): JsonResponse
    {
        $withRecord = $this->writer->delete($request->user(), $marriage);

        return response()->json(['message' => 'تم حذف الزوجة.', 'wife_record_deleted' => $withRecord]);
    }

    /** As PersonController's: the app reads the request's id and the message. */
    private static function queued(ChangeRequest $cr, string $message): JsonResponse
    {
        return response()->json([
            'change_request' => ['id' => $cr->id, 'status' => $cr->status->value],
            'message' => $message,
        ], 202);
    }
}
