<?php

namespace App\Http\Resources;

use App\Enums\ChangeRequestType;
use App\Models\ChangeRequest;
use App\Models\Marriage;
use App\Models\Person;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * A queued change. `current` (the person's present values of the changed
 * fields, for a diff view) is only given to approvers: it may hold phone. For
 * a wife's name, the marriage's present values.
 *
 * @mixin ChangeRequest
 */
class ChangeRequestResource extends JsonResource
{
    public function toArray(Request $request): array
    {
        $approver = (bool) $request->user()?->role->capabilities()['approve'];

        return [
            'id' => $this->id,
            'type' => $this->type->value,
            'status' => $this->status->value,
            'person_id' => $this->person_id,
            'payload' => $this->payload,
            'base_version' => $this->base_version,
            'current' => $approver ? $this->current() : null,
            'requested_by' => ['id' => $this->requester?->id, 'name' => $this->requester?->name],
            'reviewed_at' => $this->reviewed_at?->toIso8601String(),
            'review_note' => $this->review_note,
            'resulting_person_id' => $this->resulting_person_id,
            'created_at' => $this->created_at?->toIso8601String(),
        ];
    }

    private function current(): ?array
    {
        if ($this->type === ChangeRequestType::WifeEdit) {
            $marriage = Marriage::withTrashed()->find($this->payload['marriage_id'] ?? null);

            return $marriage === null ? null : $marriage->only(array_diff(array_keys($this->payload), ['marriage_id']));
        }
        if ($this->person_id === null || $this->type === ChangeRequestType::WifeAdd) {
            return null;
        }
        $person = Person::withTrashed()->find($this->person_id);
        if ($person === null) {
            return null;
        }
        $out = [];
        foreach (array_keys($this->payload) as $field) {
            $value = $person->getAttribute($field);
            $out[$field] = $value instanceof \BackedEnum ? $value->value : $value;
        }

        return $out;
    }
}
