<?php

namespace App\Services;

use App\Enums\Gender;
use App\Models\Marriage;
use App\Models\Person;

/**
 * Rules for linking a marriage to the wife's own record (a woman of the family),
 * so her children are recorded ONCE, under the husband, and show up on her page
 * through the link instead of being typed again under her.
 */
class MarriageLinkGuard
{
    public function __construct(private readonly LineageService $lineage) {}

    /** The Arabic reason the link is refused, or null when it is allowed. */
    public function refusal(Person $husband, int $wifeId, ?int $exceptMarriageId = null): ?string
    {
        $wife = Person::query()->find($wifeId);
        if ($wife === null) {
            return 'الزوجة غير موجودة في الشجرة.';
        }
        if ($wife->gender !== Gender::Female) {
            return 'الزوجة المرتبطة يجب أن تكون أنثى.';
        }
        if ($wife->id === $husband->id) {
            return 'لا يمكن ربط الشخص بنفسه.';
        }
        // A man of her own line: her father, grandfather, son, brother.
        $related = $this->lineage->isUnder($wife->id, $husband->id)
            || $this->lineage->isUnder($husband->id, $wife->id)
            || ($wife->mother_id !== null && $wife->mother_id === $husband->mother_id)
            || ($wife->father_id !== null && $wife->father_id === $husband->father_id)
            || ($wife->mother_id !== null && $wife->mother_id === $husband->id)
            || ($husband->mother_id !== null && $husband->mother_id === $wife->id);
        if ($related) {
            return 'لا يمكن ربط الزوجة برجل من نسبها (أبوها أو جدها أو أخوها أو ابنها).';
        }
        $duplicate = Marriage::query()
            ->where('husband_id', $husband->id)->where('wife_id', $wife->id)
            ->when($exceptMarriageId, fn ($q) => $q->where('id', '!=', $exceptMarriageId))
            ->exists();
        if ($duplicate) {
            return 'هذه الزوجة مرتبطة بهذا الزوج في بطن آخر.';
        }

        return null;
    }
}
