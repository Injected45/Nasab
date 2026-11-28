<?php

namespace App\Enums;

enum EventType: string
{
    case NewBirth = 'new_birth';
    case Gathering = 'gathering';
    case DeathNotice = 'death_notice';
}
