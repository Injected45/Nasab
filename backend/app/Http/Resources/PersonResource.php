<?php

namespace App\Http\Resources;

use App\Models\Person;
use App\Models\PersonImage;
use App\Models\User;
use App\Services\PersonPermissions;
use App\Services\TreeScope;
use App\Support\Pictures;
use App\Support\SensitiveFields;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;
use Illuminate\Support\Facades\Route;
use Illuminate\Support\Facades\URL;

/**
 * Full person card (GET /persons/{id}), with sensitive fields filtered
 * for the viewer and the viewer's permissions in `can`.
 *
 * @mixin Person
 */
class PersonResource extends JsonResource
{
    public static $wrap = null;

    public function toArray(Request $request): array
    {
        $user = $request->user();
        $masked = SensitiveFields::maskedFor($user, $this->resource, includePhone: true);
        $hidden = fn (string $f) => in_array($f, $masked, true);
        $scope = $user ? app(TreeScope::class)->for($user) : null;
        $row = $this->card($user, $masked, $hidden);

        return $scope === null ? $row : $scope->row($row);
    }

    private function card(?User $user, array $masked, \Closure $hidden): array
    {
        return [
            'id' => $this->id,
            'first_name' => $this->first_name,
            'nickname' => $this->nickname,
            'gender' => $this->gender->value,
            'is_alive' => $this->is_alive,
            'father_id' => $this->father_id,
            'mother_id' => $this->mother_id,
            'marriage_id' => $this->marriage_id,
            'birth_year' => $this->birth_year,
            'death_year' => $this->death_year,
            'birth_place' => $this->birth_place,
            'current_place' => $hidden('current_place') ? null : $this->current_place,
            'burial_place' => $this->burial_place,
            'verification' => $this->verification->value,
            'verification_source' => $this->verification_source,
            'is_locked' => $this->is_locked,
            'bio' => $this->bio,
            'phone' => $hidden('phone') ? null : $this->phone,
            'national_id' => $hidden('national_id') ? null : $this->national_id,
            'stage' => $this->stage,
            'narration' => $this->narration(),
            'has_narration' => $this->narration_path !== null,
            'images' => $this->images(),
            'version' => $this->version,
            'masked' => $masked,
            'created_at' => $this->created_at?->toIso8601String(),
            'updated_at' => $this->updated_at?->toIso8601String(),
            'can' => $user ? $this->can($user) : null,
        ];
    }

    private function narration(): ?array
    {
        if ($this->narration_path === null) {
            return null;
        }

        return [
            'title' => $this->narration_title,
            'duration_sec' => $this->narration_duration_sec,
            'url' => Route::has('narrations.stream')
                ? URL::temporarySignedRoute('narrations.stream', now()->addMinutes(30), ['person' => $this->id])
                : null,
        ];
    }

    /** Source pictures, each with signed links to its reading copy and its thumbnail ([Pictures]). */
    private function images(): array
    {
        return $this->resource->images()->get()->map(fn (PersonImage $i) => [
            'id' => $i->id,
            'title' => $i->title,
            'url' => Pictures::link('person-images.stream', ['image' => $i->id]),
            'thumb_url' => Pictures::link('person-images.stream', ['image' => $i->id], Pictures::THUMB),
        ])->all();
    }

    private function can(User $user): array
    {
        $perms = app(PersonPermissions::class);
        $update = $perms->canModify($user, $this->resource);
        $child = $perms->canAddChild($user, $this->resource);

        return [
            'update' => $update->ok,
            'direct' => $update->direct,
            'add_child' => $child->ok,
            'reason' => $update->reason,
        ];
    }
}
