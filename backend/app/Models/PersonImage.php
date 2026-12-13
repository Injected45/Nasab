<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/**
 * A picture kept as a source for a person (a page of a book or magazine).
 *
 * @property int $id
 * @property int $person_id
 * @property string $path
 * @property string $title
 */
class PersonImage extends Model
{
    protected $guarded = ['id'];

    protected function casts(): array
    {
        return ['person_id' => 'integer'];
    }

    public function person(): BelongsTo
    {
        return $this->belongsTo(Person::class);
    }
}
