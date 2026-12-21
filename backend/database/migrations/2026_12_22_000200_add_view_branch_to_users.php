<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * How wide an account sees (owner, 2026-12-22): beside his line up to the
 * ceiling, the whole offspring of one of that line. Null is his own (as
 * before), his father opens his brothers and their branches, his grandfather
 * his uncles and theirs, and so on up to the ceiling. Null for everyone at
 * first, so no account sees more than it did.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->foreignId('view_branch_person_id')->nullable()->after('view_root_person_id')->constrained('persons')->nullOnDelete();
        });
    }

    public function down(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->dropConstrainedForeignId('view_branch_person_id');
        });
    }
};
