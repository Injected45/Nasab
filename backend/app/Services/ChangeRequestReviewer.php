<?php

namespace App\Services;

use App\Enums\ChangeRequestStatus;
use App\Enums\ChangeRequestType;
use App\Models\ChangeRequest;
use App\Models\Marriage;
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
        private readonly MarriageWriter $marriages,
    ) {}

    /**
     * The request, an optional warning, and the marriage a wife's request made
     * or changed.
     *
     * @return array{0: ChangeRequest, 1: ?string, 2: ?int}
     */
    public function approve(User $reviewer, int $requestId): array
    {
        return DB::transaction(function () use ($reviewer, $requestId) {
            $cr = $this->lockPending($requestId);
            if ($cr->type->isWife()) {
                return $this->approveWife($reviewer, $cr);
            }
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
                $old = $target->first_name;
                $person = $this->writer->applyUpdate($reviewer, $target, $cr->payload);
                // A daughter renamed: her name where she is a wife follows.
                $this->marriages->followWifeName($reviewer, $person, $old);
            }

            $cr->forceFill([
                'status' => ChangeRequestStatus::Approved,
                'reviewed_by' => $reviewer->id,
                'reviewed_at' => now(),
                'resulting_person_id' => $person->id,
            ])->save();
            $this->audit->log($reviewer, 'request.approved', $cr, after: ['person_id' => $person->id]);

            return [$cr, $warning, null];
        });
    }

    /** A wife added to the husband in `person_id`, or her name corrected. */
    private function approveWife(User $reviewer, ChangeRequest $cr): array
    {
        $gone = 'السجل لم يعد موجوداً (ربما تم دمجه).';
        $warning = null;
        if ($cr->type === ChangeRequestType::WifeAdd) {
            $husband = Person::query()->find($cr->person_id);
            if ($husband === null) {
                throw ValidationException::withMessages(['person_id' => $gone]);
            }
            $marriage = $this->marriages->applyCreate($reviewer, $husband, $cr->payload);
            // Kept, so that a second approval can name the marriage it made.
            $cr->payload = [...$cr->payload, 'marriage_id' => $marriage->id];
        } else {
            $target = Marriage::query()->find($cr->payload['marriage_id'] ?? null);
            if ($target === null) {
                throw ValidationException::withMessages(['marriage_id' => $gone]);
            }
            if ($cr->base_version !== null && $cr->base_version < $target->version) {
                $warning = 'تم تعديل السجل بعد تقديم الطلب';
            }
            $old = $target->wife_name;
            $marriage = $this->marriages->applyUpdate($reviewer, $target, collect($cr->payload)->only(['wife_name'])->all());
            $this->marriages->followRecord($reviewer, $old, $marriage);
        }

        $cr->forceFill([
            'status' => ChangeRequestStatus::Approved,
            'reviewed_by' => $reviewer->id,
            'reviewed_at' => now(),
        ])->save();
        $this->audit->log($reviewer, 'request.approved', $cr, after: ['marriage_id' => $marriage->id]);

        return [$cr, $warning, $marriage->id];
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
                'resulting_marriage_id' => $cr->type->isWife() ? ($cr->payload['marriage_id'] ?? null) : null,
            ], 409));
        }

        return $cr;
    }
}
