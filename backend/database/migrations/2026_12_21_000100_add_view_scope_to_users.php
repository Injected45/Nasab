<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * What an account sees (owner, 2026-12-21): the whole tree, or only its own
 * line up to a chosen ancestor and its own descendants. The mode is explicit:
 * a ceiling that is missing never widens the view (see TreeScope).
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->string('view_scope', 10)->default('all')->after('linked_person_id');
            $table->foreignId('view_root_person_id')->nullable()->after('view_scope')->constrained('persons')->nullOnDelete();
        });

        // A member adds in his own branch from now on: the one his account is linked to.
        DB::table('users')
            ->where('role', 'member')
            ->whereNull('branch_root_person_id')
            ->whereNotNull('linked_person_id')
            ->update(['branch_root_person_id' => DB::raw('linked_person_id')]);
    }

    public function down(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->dropConstrainedForeignId('view_root_person_id');
            $table->dropColumn('view_scope');
        });
    }
};
