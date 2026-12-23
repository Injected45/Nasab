<?php

namespace App\Enums;

/**
 * What a member proposed. A wife's requests (owner, 2026-12-23: «اظافة وتعديل
 * اسم زوجته او زوجة ثانية») name the husband in `person_id`; an edit carries
 * the marriage's id in its payload and its version in `base_version`. The
 * column holds at most 10 letters.
 */
enum ChangeRequestType: string
{
    case Add = 'add';
    case Edit = 'edit';
    case WifeAdd = 'wife_add';
    case WifeEdit = 'wife_edit';

    public function isWife(): bool
    {
        return $this === self::WifeAdd || $this === self::WifeEdit;
    }
}
