<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsToMany;

/**
 * A picture of one of the family's documents («الوثائق والمصادر»), such as a
 * family tree written by hand, with the persons it tells of.
 *
 * @property int $id
 * @property string $title
 * @property ?string $note
 * @property string $path
 */
class Document extends Model
{
    protected $guarded = ['id'];

    /** Every link, merged and deleted persons too: readers filter (`DocumentResource::personIds`). */
    public function persons(): BelongsToMany
    {
        return $this->belongsToMany(Person::class, 'document_person')->withTrashed();
    }
}
