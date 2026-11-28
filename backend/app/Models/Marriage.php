<?php

namespace App\Models;

use App\Enums\OriginType;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\SoftDeletes;

/** A marriage of a husband; its children form one batn (بطن). */
class Marriage extends Model
{
    use SoftDeletes;

    protected $guarded = ['id'];

    protected $attributes = [
        'origin_type' => 'inside',
        'order' => 1,
        'version' => 1,
        'tree_version' => 0,
    ];

    protected function casts(): array
    {
        return [
            'origin_type' => OriginType::class,
            'husband_id' => 'integer',
            'wife_id' => 'integer',
            'order' => 'integer',
            'version' => 'integer',
            'tree_version' => 'integer',
        ];
    }

    public function husband(): BelongsTo
    {
        return $this->belongsTo(Person::class, 'husband_id');
    }

    public function children(): HasMany
    {
        return $this->hasMany(Person::class, 'marriage_id');
    }
}
