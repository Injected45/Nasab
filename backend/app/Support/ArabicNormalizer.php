<?php

namespace App\Support;

/**
 * Normalizes Arabic text for search so common spelling variants match.
 * Must stay identical to nasab_app/lib/domain/arabic_normalizer.dart.
 */
final class ArabicNormalizer
{
    public static function normalize(?string $text): string
    {
        if ($text === null) {
            return '';
        }
        $s = strtr($text, [
            'أ' => 'ا', 'إ' => 'ا', 'آ' => 'ا', 'ٱ' => 'ا',
            'ة' => 'ه',
            'ى' => 'ي',
        ]);
        // Tashkeel U+064B–U+0652, superscript alef U+0670, tatweel U+0640.
        $s = preg_replace('/[\x{064B}-\x{0652}\x{0670}\x{0640}]/u', '', $s);
        $s = preg_replace('/\s+/u', ' ', $s);

        return trim($s);
    }
}
