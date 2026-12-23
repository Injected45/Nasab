<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/*
 * A shorter app for a subscriber (owner, 2026-12-23): no «الرئيسية» tab, and in
 * «الإدارة» no «صلاحياتك», «الخصوصية» or «التصدير والنسخ الاحتياطي». On for
 * every new account, set per account afterwards; the accounts there before
 * keep the whole app.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->boolean('simple_ui')->default(true)->after('view_branch_person_id');
        });
        DB::table('users')->update(['simple_ui' => false]);
    }

    public function down(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->dropColumn('simple_ui');
        });
    }
};
