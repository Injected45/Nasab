<?php

namespace App\Http\Resources;

use App\Http\Controllers\Api\V1\EventController;
use App\Models\Event;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** @mixin Event */
class EventResource extends JsonResource
{
    public static $wrap = null;

    public function toArray(Request $request): array
    {
        return [
            'id' => $this->id,
            'type' => $this->type->value,
            'title' => $this->title,
            'details' => $this->details,
            'event_date' => $this->event_date?->toDateString(),
            'author' => $this->author ? ['id' => $this->author->id, 'name' => $this->author->name] : null,
            'can_delete' => $request->user() ? EventController::canDelete($request->user(), $this->resource) : false,
            'created_at' => $this->created_at?->toIso8601String(),
        ];
    }
}
