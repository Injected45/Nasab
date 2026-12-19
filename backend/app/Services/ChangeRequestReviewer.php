<?php

namespace App\Services;

use App\Enums\ChangeRequestStatus;
use App\Enums\ChangeRequestType;
use App\Models\ChangeRequest;
use App\Models\Person;
use App\Models\User;
use Illuminate\Http\Exceptions\HttpResponseException;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * Approves or rejects queued changes. Approval re-validates the payload
 * against the tree as it is now, not as it was when proposed.
 */
class ChangeRequestReviewer
{
    public function __construct(
        private readonly PersonWriter $writer,
        private readonly AuditLogger $audit,
    ) {}

    /** @return array{0: ChangeRequest, 1: ?string} the request and an optional warning */
    public function approve(User $reviewer, int $requestId): array
    {
        return DB::transaction(function () use ($reviewer, $requestId) {
            $cr = $this->lockPending($requestId);
            $warning = null;

            if ($cr->type === ChangeRequestType::Add) {
                // The parent the child was proposed under: father, or mother alone.
                $fatherId = $cr->payload['father_id'] ?? $cr->payload['mother_id'] ?? null;
                if ($fatherId === null || ! Person::query()->whereKey($fatherId)->exists()) {
                    throw ValidationException::withMessages(['father_id' => 'الأب لم يعد موجوداً في الشجرة.']);
                }
                $person = $this->writer->applyCreate($reviewer, $cr->payload);
            } else {
                $target = Person::query()->find($cr->person_id);
                if ($target === null) {
                    throw ValidationException::withMessages(['person_id' => 'السجل لم يعد موجوداً (ربما تم دمجه).']);
                }
                if ($cr->base_version !== null && $cr->base_version < $target->version) {
                    $warning = 'تم تعديل السجل بعد تقديم الطلب';
                }
                $person = $this->writer->applyUpdate($reviewer, $target, $cr->payload);
            }

            $cr->forceFill([
                'status' => ChangeRequestStatus::Approved,
                'reviewed_by' => $reviewer->id,
                'reviewed_at' => now(),
                'resulting_person_id' => $person->id,
            ])->save();
            $this->audit->log($reviewer, 'request.approved', $cr, after: ['person_id' => $person->id]);

            return [$cr, $warning];
        });
    }

    public function reject(User $reviewer, int $requestId, ?string $note): ChangeRequest
    {
        return DB::transaction(function () use ($reviewer, $requestId, $note) {
            $cr = $this->lockPending($requestId);
            $cr->forceFill([
                'status' => ChangeRequestStatus::Rejected,
                'reviewed_by' => $reviewer->id,
                'reviewed_at' => now(),
                'review_note' => $note,
            ])->save();
            $this->audit->log($reviewer, 'request.rejected', $cr, after: ['note' => $note]);

            return $cr;
        });
    }

    private function lockPending(int $id): ChangeRequest
    {
        $cr = ChangeRequest::query()->lockForUpdate()->findOrFail($id);
        if ($cr->status !== ChangeRequestStatus::Pending) {
            // With what became of it: a decision made offline may agree with it.
            throw new HttpResponseException(response()->json([
                'message' => 'تمت معالجة هذا الطلب مسبقاً.',
                'status' => $cr->status->value,
                'resulting_person_id' => $cr->resulting_person_id,
            ], 409));
        }

        return $cr;
    }
}
