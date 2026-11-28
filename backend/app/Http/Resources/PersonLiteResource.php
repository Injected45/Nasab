<?php

namespace App\Http\Resources;

use App\Models\Person;
use App\Support\SensitiveFields;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * The per-person row of the tree snapshot. Never carries phone.
 *
 * @mixin Person
 */
class PersonLiteResource extends JsonResource
{
    public function toArray(Request $request): array
    {
        $masked = SensitiveFields::maskedFor($request->user(), $this->resource, includePhone: false);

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
            'current_place' => in_array('current_place', $masked, true) ? null : $this->current_place,
            'verification' => $this->verification->value,
            'is_locked' => $this->is_locked,
            'stage' => $this->stage,
            'has_narration' => $this->narration_path !== null,
            'version' => $this->version,
            'masked' => $masked,
        ];
    }
}
