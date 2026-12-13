<?php

namespace App\Models;

use App\Enums\Gender;
use App\Enums\Verification;
use App\Support\ArabicNormalizer;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\SoftDeletes;

/**
 * A single individual in the patrilineal tree.
 *
 * @property int $id
 * @property string $first_name
 * @property ?int $father_id
 * @property ?int $marriage_id
 * @property bool $is_alive
 * @property bool $is_locked
 * @property int $version
 */
class Person extends Model
{
    use SoftDeletes;

    protected $table = 'persons';

    protected $guarded = ['id'];

    protected $attributes = [
        'gender' => 'male',
        'is_alive' => true,
        'verification' => 'documented',
        'is_locked' => false,
        'version' => 1,
        'tree_version' => 0,
    ];

    protected function casts(): array
    {
        return [
            'gender' => Gender::class,
            'verification' => Verification::class,
            'is_alive' => 'boolean',
            'is_locked' => 'boolean',
            'birth_year' => 'integer',
            'death_year' => 'integer',
            'father_id' => 'integer',
            'mother_id' => 'integer',
            'marriage_id' => 'integer',
            'version' => 'integer',
            'tree_version' => 'integer',
            'narration_duration_sec' => 'integer',
            'stage' => 'integer',
        ];
    }

    protected static function booted(): void
    {
        static::saving(function (Person $p) {
            $p->first_name_normalized = ArabicNormalizer::normalize($p->first_name);
            $p->nickname_normalized = $p->nickname === null ? null : ArabicNormalizer::normalize($p->nickname);
        });
    }

    public function father(): BelongsTo
    {
        return $this->belongsTo(Person::class, 'father_id');
    }

    public function mother(): BelongsTo
    {
        return $this->belongsTo(Person::class, 'mother_id');
    }

    public function children(): HasMany
    {
        return $this->hasMany(Person::class, 'father_id');
    }

    /** The marriage (batn) this person was born into. */
    public function marriage(): BelongsTo
    {
        return $this->belongsTo(Marriage::class, 'marriage_id');
    }

    /** Pictures kept as sources, oldest first. */
    public function images(): HasMany
    {
        return $this->hasMany(PersonImage::class)->orderBy('id');
    }

    /** Marriages where this person is the husband, ordered. */
    public function marriages(): HasMany
    {
        return $this->hasMany(Marriage::class, 'husband_id')->orderBy('order')->orderBy('id');
    }
}
