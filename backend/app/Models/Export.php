<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class Export extends Model
{
    protected $guarded = ['id'];

    protected function casts(): array
    {
        return ['include_sensitive' => 'boolean', 'user_id' => 'integer'];
    }
}
