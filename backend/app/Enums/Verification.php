<?php

namespace App\Enums;

enum Verification: string
{
    case Documented = 'documented';
    case OralTradition = 'oral_tradition';
    case HistoricalSource = 'historical_source';

    public function label(): string
    {
        return match ($this) {
            self::Documented => 'موثق',
            self::OralTradition => 'متواتر',
            self::HistoricalSource => 'مصدر تاريخي',
        };
    }
}
