<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * A change of what an account is (role, person, what it sees) no longer signs
 * it out (owner, 2026-12-22): its devices read the whole tree again instead.
 * Deltas of this account from before this version are refused (410), the
 * account's own twin of the setting tree_reset_version.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->unsignedBigInteger('tree_reset_version')->default(0)->after('view_branch_person_id');
        });
    }

    public function down(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->dropColumn('tree_reset_version');
        });
    }
};
