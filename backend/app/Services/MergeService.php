<?php

namespace App\Services;

use App\Enums\ChangeRequestStatus;
use App\Enums\ChangeRequestType;
use App\Models\ChangeRequest;
use App\Models\Marriage;
use App\Models\Person;
use App\Models\PersonImage;
use App\Models\User;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * Folds a duplicate record into the kept one (Design Decision D8): history
 * is preserved through a soft delete with merged_into_id.
 */
class MergeService
{
    public function __construct(
        private readonly LineageService $lineage,
        private readonly TreeVersion $versions,
        private readonly AuditLogger $audit,
    ) {}

    public function merge(User $user, Person $duplicate, Person $target): Person
    {
        if ($duplicate->id === $target->id) {
            throw ValidationException::withMessages(['target_id' => 'اختر سجلين مختلفين للدمج.']);
        }
        if ($this->lineage->isUnder($target->id, $duplicate->id)) {
            throw ValidationException::withMessages(['target_id' => 'لا يمكن الدمج في أحد أفراد ذرية السجل نفسه.']);
        }

        return DB::transaction(function () use ($user, $duplicate, $target) {
            $dup = Person::query()->lockForUpdate()->findOrFail($duplicate->id);
            $keep = Person::query()->lockForUpdate()->findOrFail($target->id);
            $before = $dup->attributesToArray();

            foreach (Person::query()->where('father_id', $dup->id)->lockForUpdate()->get() as $child) {
                $child->father_id = $keep->id;
                $child->version++;
                $this->versions->touch($child);
                $child->save();
            }
            foreach (Marriage::query()->where('husband_id', $dup->id)->lockForUpdate()->get() as $m) {
                $m->husband_id = $keep->id;
                $m->version++;
                $this->versions->touch($m);
                $m->save();
            }
            if ($keep->narration_path === null && $dup->narration_path !== null) {
                $keep->forceFill([
                    'narration_path' => $dup->narration_path,
                    'narration_title' => $dup->narration_title,
                    'narration_duration_sec' => $dup->narration_duration_sec,
                ]);
                $dup->narration_path = null;
            }
            PersonImage::query()->where('person_id', $dup->id)->update(['person_id' => $keep->id]);
            // A document that named both keeps one link.
            $named = DB::table('document_person')->where('person_id', $keep->id)->pluck('document_id');
            DB::table('document_person')->where('person_id', $dup->id)->whereIn('document_id', $named)->delete();
            DB::table('document_person')->where('person_id', $dup->id)->update(['person_id' => $keep->id]);
            $keep->version++;
            $this->versions->touch($keep);
            $keep->save();

            foreach (Person::query()->where('mother_id', $dup->id)->lockForUpdate()->get() as $child) {
                $child->mother_id = $keep->id;
                $child->version++;
                $this->versions->touch($child);
                $child->save();
            }
            foreach (Marriage::query()->where('wife_id', $dup->id)->lockForUpdate()->get() as $m) {
                $m->wife_id = $keep->id;
                $m->version++;
                $this->versions->touch($m);
                $m->save();
            }

            User::query()->where('branch_root_person_id', $dup->id)->update(['branch_root_person_id' => $keep->id]);
            User::query()->where('linked_person_id', $dup->id)->update(['linked_person_id' => $keep->id]);
            User::query()->where('view_root_person_id', $dup->id)->update(['view_root_person_id' => $keep->id]);
            User::query()->where('view_branch_person_id', $dup->id)->update(['view_branch_person_id' => $keep->id]);
            // Pending additions and edits that name the duplicate as father now
            // name the kept record. (Edits OF the duplicate fail at approval.)
            ChangeRequest::query()
                ->where('status', ChangeRequestStatus::Pending)
                ->get()
                ->filter(fn (ChangeRequest $cr) => ($cr->payload['father_id'] ?? null) === $dup->id)
                ->each(fn (ChangeRequest $cr) => $cr->update(['payload' => [...$cr->payload, 'father_id' => $keep->id]]));
            // His wives moved to the kept record: so do the ones proposed.
            ChangeRequest::query()
                ->where('status', ChangeRequestStatus::Pending)
                ->whereIn('type', [ChangeRequestType::WifeAdd, ChangeRequestType::WifeEdit])
                ->where('person_id', $dup->id)
                ->update(['person_id' => $keep->id]);

            $dup->merged_into_id = $keep->id;
            $this->versions->touch($dup);
            $dup->save();
            $dup->delete();

            $this->audit->log($user, 'person.merged', $dup, before: $before, after: ['merged_into_id' => $keep->id]);

            return $keep;
        });
    }
}
