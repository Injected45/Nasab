<?php

namespace App\Http\Resources;

use App\Models\Marriage;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** @mixin Marriage */
class MarriageResource extends JsonResource
{
    public static $wrap = null;

    public function toArray(Request $request): array
    {
        return [
            'id' => $this->id,
            'husband_id' => $this->husband_id,
            'wife_id' => $this->wife_id,
            'wife_name' => $this->wife_name,
            'wife_info' => $this->wife_info,
            'origin_type' => $this->origin_type->value,
            'order' => $this->order,
            'version' => $this->version,
        ];
    }
}
