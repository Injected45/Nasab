<?php

namespace App\Policies;

use App\Models\Person;
use App\Models\User;
use App\Services\PersonPermissions;
use App\Support\EditDecision;
use Illuminate\Auth\Access\Response;

/** Gate adapter over PersonPermissions (allowed = directly or via review). */
class PersonPolicy
{
    public function __construct(private readonly PersonPermissions $perms) {}

    public function update(User $user, Person $person): Response
    {
        return self::toResponse($this->perms->canModify($user, $person));
    }

    public function addChild(User $user, Person $father): Response
    {
        return self::toResponse($this->perms->canAddChild($user, $father));
    }

    public function merge(User $user): Response
    {
        return $user->role->capabilities()['merge']
            ? Response::allow()
            : Response::deny('دمج التكرارات متاح للإدارة العليا فقط.');
    }

    private static function toResponse(EditDecision $d): Response
    {
        return $d->ok ? Response::allow() : Response::deny($d->reason);
    }
}
