<?php

namespace App\Enums;

enum OriginType: string
{
    case Inside = 'inside';
    case Outside = 'outside';

    public function label(): string
    {
        return match ($this) {
            self::Inside => 'داخل العائلة/القبيلة',
            self::Outside => 'من خارج العائلة/القبيلة',
        };
    }
}
