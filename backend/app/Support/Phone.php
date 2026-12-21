<?php

namespace App\Support;

/**
 * One form for every phone of an account: +218 and nine digits for Libya
 * (written 09…, 9…, 2189…, 002189… or with Arabic digits), or + and the
 * international number. Saved and looked up only in this form, so the
 * number typed at sign-in finds the one the super admin registered.
 */
final class Phone
{
    public static function normalize(?string $raw): ?string
    {
        if ($raw === null) {
            return null;
        }
        $s = strtr($raw, [
            '٠' => '0', '١' => '1', '٢' => '2', '٣' => '3', '٤' => '4', '٥' => '5', '٦' => '6', '٧' => '7', '٨' => '8', '٩' => '9',
            '۰' => '0', '۱' => '1', '۲' => '2', '۳' => '3', '۴' => '4', '۵' => '5', '۶' => '6', '۷' => '7', '۸' => '8', '۹' => '9',
        ]);
        $s = preg_replace('/[\s\-().\x{200E}\x{200F}\x{202A}-\x{202E}]/u', '', $s) ?? '';
        if (str_starts_with($s, '00')) {
            $s = '+'.substr($s, 2);
        }
        if (str_starts_with($s, '+')) {
            $digits = substr($s, 1);
            if (! preg_match('/^[0-9]{8,15}$/D', $digits)) {
                return null;
            }
            if (str_starts_with($digits, '218')) {
                return preg_match('/^2189[0-9]{8}$/D', $digits) ? '+'.$digits : null;
            }

            return '+'.$digits;
        }
        if (preg_match('/^2189[0-9]{8}$/D', $s)) {
            return '+'.$s;
        }
        if (preg_match('/^09[0-9]{8}$/D', $s)) {
            return '+218'.substr($s, 1);
        }
        if (preg_match('/^9[0-9]{8}$/D', $s)) {
            return '+218'.$s;
        }

        return null;
    }

    /** The number as WhatsApp addresses it: digits only. */
    public static function whatsapp(string $phone): string
    {
        return ltrim($phone, '+');
    }

    /** Enough to recognise one's own number: 092••••234. */
    public static function mask(string $phone): string
    {
        $local = str_starts_with($phone, '+218') ? '0'.substr($phone, 4) : $phone;

        return substr($local, 0, 3).str_repeat('•', max(strlen($local) - 6, 2)).substr($local, -3);
    }
}
