<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * A deleted account (owner, 2026-12-23: «حذف» in the users form). The row
 * stays, so that its name stays on what it wrote (the hall, requests,
 * suggestions, history); it is marked removed_at, stopped, and its phone is
 * emptied, so the same number can be registered again as a new account.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->string('phone', 20)->nullable()->change();
            $table->timestamp('removed_at')->nullable()->after('is_active');
        });
    }

    public function down(): void
    {
        DB::table('users')->whereNull('phone')->update(['phone' => DB::raw("CONCAT('removed-', id)")]);
        Schema::table('users', function (Blueprint $table) {
            $table->dropColumn('removed_at');
            $table->string('phone', 20)->nullable(false)->change();
        });
    }
};
